// stdlib/dist/job.nu — distributed work dispatch (§7.5 Phase 11, THE KEYSTONE).
//
// Everything beneath this already exists: the consistent-hash ring decides who
// owns a key, net/transport carries opaque bytes by pubkey, dist/crdt records
// results idempotently, the cluster layer retries. This module is what turns
// distributed STATE into distributed COMPUTATION.
//
// Model: submit a task keyed by `k`; `ring_owner(k)` executes it via a
// registered handler; the result is returned to the submitter and recorded so
// duplicate delivery is harmless.
//
//   * job_submit(key, kind, payload) → task_id  — routes to ring_owner(key);
//     if this node owns the key it runs the handler locally.
//   * the owner decodes → runs the kind's handler → replies a RESULT to the
//     submitter; the first result of a task the node waits for is recorded by
//     task_id, every other one is dropped (idempotent → at-least-once + retry
//     stays safe).
//   * job_pump drains inbound SUBMIT/RESULT; job_await(task_id) hands over the
//     recorded result. The node keeps nothing of a task whose result was taken;
//     job_forget(task_id) ends one nobody will ask for.
//   * CAPABILITY DOMAINS: job_set_ring(kind, ring) scopes a task kind to its
//     own routing ring (e.g. only GPU-capable workers) — submit, ownership and
//     forwarding for that kind all resolve against the scoped ring, so a task
//     can never land on (or re-home to) a node outside its domain. Kinds
//     without a scoped ring use the main ring, unchanged.
//   * OWNERSHIP MOVED MID-FLIGHT: a node that receives a SUBMIT for a key it
//     no longer owns (the ring changed) FORWARDS it to the current owner
//     rather than dropping or mis-executing it — so killing a worker re-homes
//     its keys and the job still completes.
//
// Invariant (compute): a key is owned by exactly one node per epoch; a task
// executes at-least-once; its effect is idempotent (pure handlers) or leased
// (§7.5 Phase 12, dist/lease.nu — for side-effecting handlers).
//
// The protocol codec, handler registry, routing decision and result store are
// pure; only job_submit / job_pump touch the transport.
//
// A JobNode is a handle: every copy is the same node, and its last owner
// releases it with its handlers and results (job_node_free is an early
// release, optional). It shares the Transport and the rings it is given.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/dist/ring.nu`
$ `stdlib/net/transport.nu`
$ `stdlib/core/rcbox.nu`
$ `stdlib/core/box.nu`

@ job_submit_t → i { ^ 1 }

@ job_result_t → i { ^ 2 }

@ __job_cpy ( Vec u ) v → ( Vec u ) {
    : ( Vec u ) o ( vec_with_cap [u] ( vec_len [u] v ) )
    ( vec_extend [u] o v )
    ^ o
}

@ __job_veq ( Vec u ) a ( Vec u ) b → b {
    : i n ( vec_len [u] a )
    ? != n ( vec_len [u] b ) { ^ F } {}
    : ~ b e T : ~ i k 0
    ~ & e < k n {
        : i x ?? ( vec_get [u] a k ) { T t → # i t F → -1 }
        : i y ?? ( vec_get [u] b k ) { T t → # i t F → -2 }
        ? != x y { = e F } {}
        = k + k 1
    }
    ^ e
}

// ── wire protocol ────────────────────────────────────────────────
// SUBMIT: [1][task_id:8][kind:4][slen:2][submitter_pk][klen:2][key][payload…]
// RESULT: [2][task_id:8][payload…]
// payload runs to the end of the buffer (transport delivers whole messages).

: JobMsg {
    i mtype
    i task_id
    i kind
    ( Vec u ) submitter
    ( Vec u ) key
    ( Vec u ) payload
}

// Let go of `m` now rather than at the end of its owner's scope.
@ jobmsg_free sink JobMsg m → v {}

@ __job_put_blob ( Vec u ) b ( Vec u ) blob → v {
    ( bytes_push_u16_be b # u16 ( vec_len [u] blob ) )
    ( vec_extend [u] b blob )
}

@ job_build_submit i task_id i kind ( Vec u ) submitter ( Vec u ) key ( Vec u ) payload → ( Vec u ) {
    : ( Vec u ) b ( vec_new [u] )
    ( vec_push [u] b # u ( job_submit_t ) )
    ( bytes_push_u64_be b # u64 task_id )
    ( bytes_push_u32_be b # u32 kind )
    ( __job_put_blob b submitter )
    ( __job_put_blob b key )
    ( vec_extend [u] b payload )
    ^ b
}

@ job_build_result i task_id ( Vec u ) payload → ( Vec u ) {
    : ( Vec u ) b ( vec_new [u] )
    ( vec_push [u] b # u ( job_result_t ) )
    ( bytes_push_u64_be b # u64 task_id )
    ( vec_extend [u] b payload )
    ^ b
}

// A decoder cursor is the buffer plus an offset the readers advance in
// place (`inout`): nothing to allocate, nothing to release.
@ __jc_u8 ( Vec u ) b inout i off → i { : i v ?? ( vec_get [u] b off ) { T x → # i x F → 0 } = off + off 1 ^ v }

@ __jc_u16 ( Vec u ) b inout i off → i { : i v ?? ( bytes_read_u16_be b off ) { T x → # i x F → 0 } = off + off 2 ^ v }

@ __jc_u32 ( Vec u ) b inout i off → i { : i v ?? ( bytes_read_u32_be b off ) { T x → # i x F → 0 } = off + off 4 ^ v }

@ __jc_u64 ( Vec u ) b inout i off → i { : i v ?? ( bytes_read_u64_be b off ) { T x → # i x F → 0 } = off + off 8 ^ v }

@ __jc_blob ( Vec u ) b inout i off i n → ( Vec u ) {
    : ( Vec u ) o ( vec_with_cap [u] n )
    : ~ i k 0
    ~ < k n { ?? ( vec_get [u] b + off k ) { T x → ( vec_push [u] o x ) F → {} } = k + k 1 }
    = off + off n
    ^ o
}

@ __jc_rest ( Vec u ) b inout i off → ( Vec u ) {
    : i n ( vec_len [u] b )
    ^ ( __jc_blob b off - n off )
}

@ jobmsg_decode ( Vec u ) buf → JobMsg {
    : ~ i off 0
    : i mtype ( __jc_u8 buf off )
    : i task_id ( __jc_u64 buf off )
    : ~ i kind 0
    : ~ ( Vec u ) submitter ( vec_new [u] )
    : ~ ( Vec u ) key ( vec_new [u] )
    ? == mtype ( job_submit_t ) {
        = kind ( __jc_u32 buf off )
        : i slen ( __jc_u16 buf off )
        = submitter ( __jc_blob buf off slen )
        : i klen ( __jc_u16 buf off )
        = key ( __jc_blob buf off klen )
    } {}
    : ( Vec u ) payload ( __jc_rest buf off )
    ^ @ JobMsg { mtype task_id kind submitter key payload }
}
// ── node: ring + transport + handler registry + result store ─────

: JobHandler {
    i kind
    ( @ ( Vec u ) ( Vec u ) ) fn
}

// A capability-scoped routing ring for one task kind (e.g. only GPU-capable
// workers). Kinds without an entry route on the node's main ring.
: JobKindRing {
    i kind
    Ring ring  // shared with the caller
}
// A task this node submitted: its result, F until that is here. `over`: the
// result was taken, or nobody wants it.
: JobTask {
    i id
    b over
    ? ( Vec u ) result
}

: JobNodeImpl {
    Transport transport  // shared with the caller
    Ring ring  // the main ring, shared with the caller
    ( Vec u ) self_pk
    i replica  // this node's stable replica id → unique task ids
    i next_task
    ( Vec ( Box JobHandler ) ) handlers
    // The tasks submitted, in the order of their ids. Those that are over stay
    // until they are half of the list, so one is found and ended in a few steps
    // however many wait.
    ( Vec JobTask ) tasks
    i over  // how many of `tasks` are
    ( Vec JobKindRing ) kind_rings  // per-kind routing domains
}

// A JobNode is a handle on its state in an rcbox (stdlib/core/rcbox.nu):
// every copy is the same state, and the last owner releases it.
: JobNode { ( Shared JobNodeImpl ) ctl }

@ JobNode_share JobNode h → JobNode { ^ @ JobNode { ( shared_clone [JobNodeImpl] . h ctl ) } }

@ JobNode_drop sink JobNode h → v {}

@ __JobNode_ptr JobNode h → *JobNodeImpl { ^ ( shared_ptr [JobNodeImpl] . h ctl ) }

@ job_node_new Transport transport Ring ring ( Vec u ) self_pk i replica → JobNode {
    : ( Shared JobNodeImpl ) n__box ( shared_zero [JobNodeImpl] )
    : *JobNodeImpl n ( shared_ptr [JobNodeImpl] n__box )
    = . n transport ( Transport_share transport )
    = . n ring ( Ring_share ring )
    = . n self_pk ( __job_cpy self_pk )
    = . n replica replica
    = . n next_task 0
    = . n handlers ( vec_new [( Box JobHandler )] )
    = . n tasks ( vec_new [JobTask] )
    = . n over 0
    = . n kind_rings ( vec_new [JobKindRing] )
    ^ @ JobNode { n__box }
}

// Let go of `n` now rather than at the end of its owner's scope.
@ job_node_free sink JobNode n → v {}

// This node's own pubkey, lent.
@ job_node_self_pk JobNode n__h → ( Vec u ) {
    : *JobNodeImpl n ( __JobNode_ptr n__h )
    ^ . n self_pk
}

// Register a handler for a task kind: payload bytes → result bytes.
@ job_register JobNode n__h i kind ( @ ( Vec u ) ( Vec u ) ) fn → v {
    : *JobNodeImpl n ( __JobNode_ptr n__h )
    : ( Box JobHandler ) jh__b ( box_zero [JobHandler] )
    : *JobHandler jh # *JobHandler ( box_ptr [JobHandler] jh__b )
    = . jh kind kind
    = . jh fn fn
    ( vec_push [( Box JobHandler )] . n handlers jh__b )
}

// Scope a task kind to a routing ring (a capability domain): submit, ownership
// and mid-flight forwarding for that kind all resolve against `ring` instead of
// the node's main ring. EVERY node in the cluster must scope the same kind to
// an equivalently-built ring, or forwarding re-homes across domains. The node
// shares the ring (as it shares the main one). Setting a kind twice replaces
// the ring (e.g. after rebuilding the domain on churn).
@ job_set_ring JobNode n__h i kind Ring ring → v {
    : *JobNodeImpl n ( __JobNode_ptr n__h )
    : i at ( __job_kind_ring_idx n kind )
    ? >= at 0 {
        ( vec_set [JobKindRing] . n kind_rings at @ JobKindRing { kind ( Ring_share ring ) } )
    } {
        ( vec_push [JobKindRing] . n kind_rings @ JobKindRing { kind ( Ring_share ring ) } )
    }
}

// Index of a kind's scoped ring, or -1.
@ __job_kind_ring_idx * JobNodeImpl n i kind → i {
    : i kn ( vec_len [JobKindRing] . n kind_rings )
    : ~ i found -1
    : ~ i k 0
    ~ & < found 0 < k kn {
        ?? ( vec_get [JobKindRing] . n kind_rings k ) {
            T kr → { ? == . kr kind kind { = found k } {} }
            F → {}
        }
        = k + k 1
    }
    ^ found
}

// The routing ring for a kind: its scoped ring if set, else the main ring
// (another owner of it).
@ __job_ring_for * JobNodeImpl n i kind → Ring {
    ?? ( vec_get [JobKindRing] . n kind_rings ( __job_kind_ring_idx n kind ) ) {
        T kr → { ^ ( Ring_share . kr ring ) }
        F → {}
    }
    ^ ( Ring_share . n ring )
}

@ __job_handler * JobNodeImpl n i kind → s {
    : i hn ( vec_len [( Box JobHandler )] . n handlers )
    : ~ s found # s 0
    : ~ i k 0
    ~ & == # i found 0 < k hn {
        : s pp # s ( box_ptr [JobHandler] ( vec_at [( Box JobHandler )] . n handlers k ) )
        ? != # i pp 0 { : *JobHandler jh # *JobHandler pp ? == . jh kind kind { = found pp } {} } {}
        = k + k 1
    }
    ^ found
}

// Run the registered handler for a kind (empty Vec if none registered).
@ _job_execute JobNode n__h i kind ( Vec u ) payload → ( Vec u ) {
    : *JobNodeImpl n ( __JobNode_ptr n__h )
    : s hp ( __job_handler n kind )
    ? == # i hp 0 { ^ ( vec_new [u] ) } {}
    : *JobHandler jh # *JobHandler hp
    : ( @ ( Vec u ) ( Vec u ) ) h . jh fn
    ^ ( h payload )
}

// The place of a task the node still has in its list, else -1.
@ __job_at * JobNodeImpl n i task_id → i {
    : ~ i lo 0
    : ~ i hi ( vec_len [JobTask] . n tasks )
    ~ < lo hi {
        : i mid / + lo hi 2
        ? < . ( vec_at [JobTask] . n tasks mid ) id task_id { = lo + mid 1 } { = hi mid }
    }
    ^ ?? ( vec_get [JobTask] . n tasks lo ) {
        T task → ? && == . task id task_id ! . task over lo -1
        F → -1
    }
}

@ __job_put * JobNodeImpl n i at sink JobTask task → ?( Vec u ) {
    ^ ?? ( vec_replace [JobTask] . n tasks at task ) {
        T was → . was result
        F → @ ?( Vec u ) { F # ( Vec u ) 0 }
    }
}

// End the task at `at`: its result, if that is here.
@ __job_end * JobNodeImpl n i at → ?( Vec u ) {
    : i id . ( vec_at [JobTask] . n tasks at ) id
    : ?( Vec u ) result ( __job_put n at @ JobTask { id T @ ?( Vec u ) { F # ( Vec u ) 0 } } )
    = . n over + . n over 1
    ? > * 2 . n over ( vec_len [JobTask] . n tasks ) {
        ( vec_retain [JobTask] . n tasks \ JobTask t → b { ^ ! . t over } )
        = . n over 0
    } {}
    ^ result
}

// Is the task at `at` one whose result is here?
@ __job_done * JobNodeImpl n i at → b {
    ? < at 0 { ^ F } {}
    ^ ?? . ( vec_at [JobTask] . n tasks at ) result { T _ → T F → F }
}

// Record the result of a task this node waits for. A second delivery, and a
// result nobody here asked for, change nothing.
@ __job_record * JobNodeImpl n i task_id sink ( Vec u ) result → v {
    : i at ( __job_at n task_id )
    ? && >= at 0 ! ( __job_done n at ) {
        : ?( Vec u ) _none ( __job_put n at @ JobTask { task_id F @ ?( Vec u ) { T result } } )
    } {}
}

// Is the task's result here, and not yet taken?
@ job_has JobNode n__h i task_id → b {
    : *JobNodeImpl n ( __JobNode_ptr n__h )
    ^ ( __job_done n ( __job_at n task_id ) )
}

// The task's result, handed over: the node keeps nothing of the task. None
// while the result is not here, and for a task whose result was taken.
@ job_await JobNode n__h i task_id → ?( Vec u ) {
    : *JobNodeImpl n ( __JobNode_ptr n__h )
    : i at ( __job_at n task_id )
    ? ! ( __job_done n at ) { ^ @ ?( Vec u ) { F # ( Vec u ) 0 } } {}
    ^ ( __job_end n at )
}

// The caller will not ask for this task's result: whether it is here or still
// to come, the node drops it.
@ job_forget JobNode n__h i task_id → v {
    : *JobNodeImpl n ( __JobNode_ptr n__h )
    : i at ( __job_at n task_id )
    ? >= at 0 { : ?( Vec u ) _dropped ( __job_end n at ) } {}
}

// The current owner pubkey for a key (from the live ring), copied or None.
@ job_owner_pk JobNode n__h ( Vec u ) key → ?( Vec u ) {
    : *JobNodeImpl n ( __JobNode_ptr n__h )
    ^ ( ring_owner_pk . n ring key )
}

// Does this node own `key` on the given ring?
@ __job_owns_ring * JobNodeImpl n Ring ring ( Vec u ) key → b {
    : ?( Vec u ) o ( ring_owner_pk ring key )
    ^ ?? o { T pk → { : b same ( __job_veq pk . n self_pk ) same } F → F }
}

// Does this node currently own `key`? (main ring — kind-agnostic)
@ job_owns JobNode n__h ( Vec u ) key → b {
    : *JobNodeImpl n ( __JobNode_ptr n__h )
    ^ ( __job_owns_ring n . n ring key )
}

// The id of a new task, whose result the node waits for from here on.
@ _job_unique JobNode n__h → i {
    : *JobNodeImpl n ( __JobNode_ptr n__h )
    : i id + * . n replica 1000000000 . n next_task
    = . n next_task + . n next_task 1
    ( vec_push [JobTask] . n tasks @ JobTask { id F @ ?( Vec u ) { F # ( Vec u ) 0 } } )
    ^ id
}

// ── dispatch (transport adapter) ─────────────────────────────────

// Submit a task keyed by `key`. If this node owns the key it runs the handler
// immediately and records the result locally; otherwise it routes a SUBMIT to
// the current owner. Returns the task_id to await, or to forget.
@ job_submit JobNode n__h i kind ( Vec u ) key ( Vec u ) payload → i {
    : *JobNodeImpl n ( __JobNode_ptr n__h )
    : i tid ( _job_unique n__h )
    : Ring ring ( __job_ring_for n kind )
    ? ( __job_owns_ring n ring key ) {
        ( __job_record n tid ( _job_execute n__h kind payload ) )
    } {
        : ?( Vec u ) o ( ring_owner_pk ring key )
        ?? o {
            T owner → {
                : ( Vec u ) msg ( job_build_submit tid kind . n self_pk key payload )
                ?? ( transport_send . n transport owner msg ) { T _ → {} F _ → {} }
            }
            F → {}
        }
    }
    ^ tid
}

// Owner side: a SUBMIT arrived. Execute if we own the key and reply a RESULT
// to the submitter; otherwise FORWARD to the current owner (re-home).
@ job_on_submit JobNode n__h JobMsg m → v {
    : *JobNodeImpl n ( __JobNode_ptr n__h )
    : Ring ring ( __job_ring_for n . m kind )
    ? ( __job_owns_ring n ring . m key ) {
        : ( Vec u ) res ( _job_execute n__h . m kind . m payload )
        : ( Vec u ) reply ( job_build_result . m task_id res )
        ?? ( transport_send . n transport . m submitter reply ) { T _ → {} F _ → {} }
    } {
        : ?( Vec u ) o ( ring_owner_pk ring . m key )
        ?? o {
            T owner → {
                ? ! ( __job_veq owner . n self_pk ) {
                    : ( Vec u ) fwd ( job_build_submit . m task_id . m kind . m submitter . m key . m payload )
                    ?? ( transport_send . n transport owner fwd ) { T _ → {} F _ → {} }
                } {}
            }
            F → {}
        }
    }
}

// Submitter side: a RESULT arrived → record it (idempotent).
@ job_on_result JobNode n__h JobMsg m → v {
    : *JobNodeImpl n ( __JobNode_ptr n__h )
    ( __job_record n . m task_id ( __job_cpy . m payload ) )
}

// Drain inbound transport messages, dispatching SUBMIT / RESULT.
@ job_pump JobNode n__h i max → v {
    : *JobNodeImpl n ( __JobNode_ptr n__h )
    : ~ b more T
    ~ more {
        ?? ( transport_recv . n transport max ) {
            T tm → {
                : JobMsg m ( jobmsg_decode . tm payload )
                ? == . m mtype ( job_submit_t ) { ( job_on_submit n__h m ) } {}
                ? == . m mtype ( job_result_t ) { ( job_on_result n__h m ) } {}
            }
            F → { = more F }
        }
    }
}
