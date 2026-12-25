// stdlib/ext/mcp_tasks.nu — the `io.modelcontextprotocol/tasks` extension.
//
// The tasks extension lets a server answer a `tools/call` with an
// asynchronous TASK HANDLE instead of a final result: the client polls
// `tasks/get` until the task reaches a terminal status and then reads
// the real `CallToolResult` out of the task's `result` field. It is the
// right shape for expensive computations, batch jobs and anything that
// maps onto an external job API — work that would otherwise hold a
// JSON-RPC response open for minutes.
//
// Spec: https://tasks.extensions.modelcontextprotocol.io/specification/draft/tasks
//
// ── What this module is ─────────────────────────────────────────────
//
// A TASK STORE plus the wire shapes, capability negotiation and the
// three `tasks/*` request handlers. It is pure data structures + JSON —
// no sockets, no threads, no execution engine — so it is fully
// unit-testable and composes with either transport (`mcp_stdio.nu`,
// `mcp_http.nu`).
//
// This module does NOT run the work. NURL has no closure-in-struct
// support (see the note at the top of `mcp.nu`), and in practice a
// server that wants tasks already owns a job engine of its own. The
// division of labour is:
//
//   * this module owns the task RECORD — id, status, timestamps, TTL,
//     the stored result/error/inputRequests, and the wire encoding;
//   * the server owns the WORK — it decides which calls become tasks,
//     drives its own scheduler, and calls `mcp_task_complete` /
//     `mcp_task_fail` / `mcp_task_request_input` when state changes.
//
// A task carries an opaque `link` integer for exactly this: stash your
// own job id in it and look the job back up when a poll arrives.
//
// ── Capability negotiation ──────────────────────────────────────────
//
// Task creation is SERVER-DIRECTED. The client only signals that it can
// *handle* a task, per-request, in
// `params._meta["io.modelcontextprotocol/clientCapabilities"].extensions`;
// the server then decides per request whether to materialize one. Two
// hard rules from the spec, both enforced by helpers here:
//
//   * a server MUST NOT return `CreateTaskResult` to a client that did
//     not declare the extension ON THAT REQUEST — gate every call site
//     with `mcp_request_declares_tasks`;
//   * a non-declaring client issuing `tasks/get` / `tasks/update` /
//     `tasks/cancel` MUST get error -32003 —
//     `mcp_tasks_dispatch` does this for you.
//
// NOTE on -32003: the base 2026-07-28 spec renumbered its reserved
// codes into -32020..-32099 (`mcp_err_missing_client_capability` =
// -32021 in `mcp.nu`), but the tasks extension draft still pins
// MISSING_REQUIRED_CLIENT_CAPABILITY to -32003. The extension is
// normative for its own methods, so `mcp_tasks_err_missing_capability`
// is -32003 here. Revisit if the extension is renumbered to match.
//
// ── API ─────────────────────────────────────────────────────────────
//
// Identity + status:
//   ( mcp_tasks_ext_id )                       → s   extension label
//   ( mcp_task_status_name st )                → s   "working" | …
//   ( mcp_task_status_from_name name )         → i   -1 when unknown
//   ( mcp_task_status_is_terminal st )         → b
//
// Capability negotiation:
//   ( mcp_tasks_capability_json )              → Json  {"io.…/tasks":{}}
//   ( mcp_caps_declare_extension caps ext )    → v     caps.extensions[ext]={}
//   ( mcp_caps_declare_tasks caps )            → v
//   ( mcp_request_has_extension req ext )      → b
//   ( mcp_request_declares_tasks req )         → b
//   ( mcp_missing_capability_response id ext ) → Json  -32003 + data
//   ( mcp_task_invalid_id_response id msg )    → Json  -32602
//
// Store + task lifecycle (`McpTask t` is a handle on one task):
//   ( mcp_task_store_new )                          → McpTaskStore
//   ( mcp_task_store_count store )                  → i
//   ( mcp_task_store_max )                          → i    2048
//   ( mcp_task_create store method tool args ttl poll ) → McpTask  CONSUMES args
//   ( mcp_task_find store id )                      → ?McpTask
//   ( mcp_task_nth store k )                        → ?McpTask  live-task sweep
//   ( mcp_task_store_sweep store now )              → i    expired dropped
//   ( mcp_task_store_free store )                   → v    early release (optional)
//
//   ( mcp_task_id t )              → s     borrowed
//   ( mcp_task_status t )          → i
//   ( mcp_task_tool t )            → s     borrowed
//   ( mcp_task_method t )          → s     borrowed
//   ( mcp_task_args t )            → Json  lent by the task
//   ( mcp_task_link t )            → i
//   ( mcp_task_set_link t v )      → v
//   ( mcp_task_cancel_requested t ) → b    cooperative cancel signal
//
//   ( mcp_task_set_working t msg )        → v
//   ( mcp_task_set_message t msg )        → v     status unchanged
//   ( mcp_task_complete t result )        → v     CONSUMES result
//   ( mcp_task_fail t code message )      → v
//   ( mcp_task_fail_error t error )       → v     CONSUMES error
//   ( mcp_task_cancel t )                 → v
//   ( mcp_task_request_input t requests )  → v    CONSUMES requests
//   ( mcp_task_take_input_responses t )   → ?Json owned; clears
//
// Wire shapes:
//   ( mcp_task_create_result t )   → Json  CreateTaskResult, resultType "task"
//   ( mcp_task_detail t )          → Json  DetailedTask (tasks/get body)
//   ( mcp_task_notification t )    → Json  notifications/tasks envelope
//   ( mcp_tasks_listen_ids params ) → ( Vec String )  subscriptions/listen
//   ( mcp_tasks_subscribed_notification ids ) → Json  CONSUMES ids
//
// Request handling:
//   ( mcp_tasks_is_method method )                 → b
//   ( mcp_tasks_handle_get store id params )       → Json
//   ( mcp_tasks_handle_update store id params )    → Json
//   ( mcp_tasks_handle_cancel store id params )    → Json
//   ( mcp_tasks_dispatch store req id method )     → ?Json
//
// `mcp_tasks_dispatch` is the whole `tasks/*` surface in one call:
// None when `method` is not a tasks method, otherwise the capability
// gate, the taskId lookup and the right handler. A server that must
// refresh its own job state before answering a poll should instead
// intercept `tasks/get` itself, advance the job, and then call
// `mcp_tasks_handle_get` — that is why the handlers are exported
// individually.
//
// ── Memory model ────────────────────────────────────────────────────
//
// A task belongs to the store's list and to every `McpTask` handle on
// it, and its last owner releases it with every Json inside it
// (`mcp_task_store_free` is an optional early release of the store). A
// handle stays good after the store has let its task go — evicted at the
// cap, swept past its TTL, or the store itself released: the task is
// then no longer found by id, and nothing done to it reaches a client.
// Functions taking a Json CONSUME it; `mcp_task_args` is the one
// BORROWING accessor, and what `mcp_task_take_input_responses` hands
// back is the caller's own.

$ `stdlib/ext/mcp.nu`
$ `stdlib/ext/json.nu`
$ `stdlib/std/random.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/subtle.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/rcbox.nu`
$ `stdlib/core/mem.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/hash_keyed.nu`

// ── Constants ───────────────────────────────────────────────────────

: i mcp_task_working 0
: i mcp_task_input_required 1
: i mcp_task_completed 2
: i mcp_task_failed 3
: i mcp_task_cancelled 4

// MISSING_REQUIRED_CLIENT_CAPABILITY as pinned by the tasks extension
// draft (the base spec's own renumbered code is -32021; see the header).
: i mcp_tasks_err_missing_capability -32003

@ mcp_tasks_ext_id → s { ^ `io.modelcontextprotocol/tasks` }

@ mcp_task_status_name i st → s {
    ? == st mcp_task_input_required { ^ `input_required` } {}
    ? == st mcp_task_completed { ^ `completed` } {}
    ? == st mcp_task_failed { ^ `failed` } {}
    ? == st mcp_task_cancelled { ^ `cancelled` } {}
    ^ `working`
}

@ mcp_task_status_from_name s name → i {
    ? != 0 ( nurl_str_eq name `working` ) { ^ mcp_task_working } {}
    ? != 0 ( nurl_str_eq name `input_required` ) { ^ mcp_task_input_required } {}
    ? != 0 ( nurl_str_eq name `completed` ) { ^ mcp_task_completed } {}
    ? != 0 ( nurl_str_eq name `failed` ) { ^ mcp_task_failed } {}
    ? != 0 ( nurl_str_eq name `cancelled` ) { ^ mcp_task_cancelled } {}
    ^ -1
}

// completed / failed / cancelled are terminal; working and
// input_required are not (input_required resumes via tasks/update).
@ mcp_task_status_is_terminal i st → b {
    ^ | == st mcp_task_completed | == st mcp_task_failed == st mcp_task_cancelled
}

// ── Capability negotiation ──────────────────────────────────────────

// The `extensions` object a tasks-capable peer declares:
// {"io.modelcontextprotocol/tasks": {}}. Empty object = supported, no
// extension-specific settings are defined.
@ mcp_tasks_capability_json → Json {
    : Json exts ( json_obj_new )
    ( json_obj_set exts ( mcp_tasks_ext_id ) ( json_obj_new ) )
    ^ exts
}

// Declare an extension in a `capabilities` object (the shape
// `server/discover` returns), creating `extensions` when absent.
@ mcp_caps_declare_extension Json caps s ext → v {
    : ?Json e ( json_obj_get caps `extensions` )
    ?? e {
        T ev → { ( json_obj_set ev ext ( json_obj_new ) ) }
        F _ → {
            : Json exts ( json_obj_new )
            ( json_obj_set exts ext ( json_obj_new ) )
            ( json_obj_set caps `extensions` exts )
        }
    }
}

@ mcp_caps_declare_tasks Json caps → v {
    ( mcp_caps_declare_extension caps ( mcp_tasks_ext_id ) )
}

// Does this request declare `ext` in its per-request client
// capabilities? Path:
// params._meta["io.modelcontextprotocol/clientCapabilities"].extensions[ext]
// A legacy (handshake-era) request has no `_meta` and so declares
// nothing — which is the correct answer: the spec forbids returning a
// CreateTaskResult to it.
@ mcp_request_has_extension Json req s ext → b {
    : ?Json p ( json_obj_get req `params` )
    ?? p {
        T pv → {
            : ?Json m ( json_obj_get pv `_meta` )
            ?? m {
                T mv → {
                    : ?Json c ( json_obj_get mv `io.modelcontextprotocol/clientCapabilities` )
                    ?? c {
                        T cv → {
                            : ?Json x ( json_obj_get cv `extensions` )
                            ?? x {
                                T xv → { ^ ( json_obj_has xv ext ) }
                                F _ → { ^ F }
                            }
                        }
                        F _ → { ^ F }
                    }
                }
                F _ → { ^ F }
            }
        }
        F _ → { ^ F }
    }
}

@ mcp_request_declares_tasks Json req → b {
    ^ ( mcp_request_has_extension req ( mcp_tasks_ext_id ) )
}

// -32003 with the `data.requiredCapabilities` payload the spec shows,
// so a client can see exactly which extension it is missing.
@ mcp_missing_capability_response Json id s ext → Json {
    : Json exts ( json_obj_new )
    ( json_obj_set exts ext ( json_obj_new ) )
    : Json req_caps ( json_obj_new )
    ( json_obj_set req_caps `extensions` exts )
    : Json data ( json_obj_new )
    ( json_obj_set data `requiredCapabilities` req_caps )
    ^ ( mcp_response_error_data id mcp_tasks_err_missing_capability
    `Missing required client capability` data )
}

@ mcp_tasks_missing_capability_response Json id → Json {
    ^ ( mcp_missing_capability_response id ( mcp_tasks_ext_id ) )
}

// Unknown / expired taskId → -32602 (Invalid params), per the spec's
// "Protocol Errors" table.
@ mcp_task_invalid_id_response Json id s message → Json {
    ^ ( mcp_response_error id mcp_err_invalid_params message )
}

// ── Task record + store ─────────────────────────────────────────────
//
// Tasks live on the heap, each in its own rcbox, so that field writes
// (`= . t status …`) hit the real record rather than a Vec-element copy.
// An `McpTask` handle is one owner of that box: the store's list holds
// one, and every handle `mcp_task_create`, `_find` and `_nth` give out
// is another. A task the list lets go of — evicted at the cap, swept
// past its TTL — lives on until its last handle goes.
//
// One lock guards a store and every task in it: each function below
// holds it for its whole call (the `__…_l` helpers expect it held), so
// the HTTP server's workers and the application's own threads may use
// one store at once. A task's id, method, tool and arguments never
// change once it is made; the views of them stay good while it lives.

: McpTaskImpl {
    String id  // 32 hex chars of CSPRNG output — unguessable (spec: security)
    i status
    String status_message
    i created_ms
    i updated_ms
    i ttl_ms  // < 0 → unlimited (encoded as JSON null)
    i poll_ms  // <= 0 → pollIntervalMs omitted
    String method  // augmented request's method, e.g. "tools/call"
    String tool  // tool name for tools/call, else empty
    Json args  // the original request arguments (owned)
    Json result  // CallToolResult once completed (JNull before)
    Json error  // JSON-RPC error object once failed (JNull before)
    Json input_requests  // outstanding server→client requests (JObj)
    Json input_responses  // responses delivered by tasks/update (JObj)
    i link  // opaque server-side handle (own job id); 0 = unused
    i cancel_req  // 1 once tasks/cancel was seen (cooperative signal)
    Mutex mu  // the store's lock
}

// A handle on one task (stdlib/core/rcbox.nu): every copy — the store's,
// the caller's — is the same task, and the last owner drops the
// McpTaskImpl and every String / Json in it.
: McpTask { ( Shared McpTaskImpl ) ctl }

// Its copies are used by several threads at once — the store's by the
// HTTP server's workers answering tasks/*, the application's by the
// thread that drives the work. That is an assertion, not a proof
// (stdlib/core/marker.nu). What backs it: every function here that reads
// or changes a task's state holds the store's lock (the task's `mu`) for
// its whole call, and what one reads without it — id, method, tool,
// arguments — never changes once the task is made.
% Sync McpTask {}

@ McpTask_share McpTask h → McpTask { ^ @ McpTask { ( shared_clone [McpTaskImpl] . h ctl ) } }

@ McpTask_drop sink McpTask h → v {}

// The task in place (borrowed: good while `h` is).
@ __mt_ptr McpTask h → *McpTaskImpl { ^ ( shared_ptr [McpTaskImpl] . h ctl ) }

// `tasks` is in the order of making. A task is found in the bucket its id's
// keyed hash (stdlib/std/hash_keyed.nu) names: a power of two of them, at
// least as many as there are tasks.
: McpTaskStoreImpl {
    ( Vec McpTask ) tasks
    ( Vec ( Vec McpTask ) ) buckets
    i lapse_ms  // no task's TTL runs out before this; -1: none has one
    Mutex mu
}

// A handle on the store in an rcbox: every copy — the caller's, the one a
// server keeps (mcp_server_set_task_store) — is the same task list, and
// the last owner releases it.
: McpTaskStore { ( Shared McpTaskStoreImpl ) ctl }

// Its copies are used by several threads at once — the HTTP server's
// workers dispatching tasks/*, the application driving its jobs. That is
// an assertion, not a proof (stdlib/core/marker.nu). What backs it: every
// function here that reads or changes the list or a task holds the
// store's one lock for its whole call.
% Sync McpTaskStore {}

@ McpTaskStore_share McpTaskStore h → McpTaskStore { ^ @ McpTaskStore { ( shared_clone [McpTaskStoreImpl] . h ctl ) } }

@ McpTaskStore_drop sink McpTaskStore h → v {}

@ __mts_ptr McpTaskStore h → *McpTaskStoreImpl { ^ ( shared_ptr [McpTaskStoreImpl] . h ctl ) }

// The number of the bucket for `id`; there is one.
@ __mts_bucket McpTaskStore store s id → i {
    ^ & ( hash_untrusted id ) - ( vec_len [( Vec McpTask )] . ( __mts_ptr store ) buckets ) 1
}

@ __mts_into_bucket McpTaskStore store McpTask t → v {
    : ( Vec McpTask ) b ( vec_at [( Vec McpTask )] . ( __mts_ptr store ) buckets ( __mts_bucket store ( mcp_task_id t ) ) )
    ( vec_push [McpTask] b ( McpTask_share t ) )
}

// Room for one task more: twice the buckets when there are too few.
@ __mts_buckets_grow McpTaskStore store → v {
    : *McpTaskStoreImpl p ( __mts_ptr store )
    : i have ( vec_len [( Vec McpTask )] . p buckets )
    ? < ( vec_len [McpTask] . p tasks ) have { ^ } {}
    ( vec_clear [( Vec McpTask )] . p buckets )
    : ~ i k ? == have 0 16 * 2 have
    ~ > k 0 { ( vec_push [( Vec McpTask )] . p buckets ( vec_new [McpTask] ) ) = k - k 1 }
    : ( Vec McpTask ) all . p tasks
    ~ t all { ( __mts_into_bucket store t ) }
}

// The store's task list (its own, lent).
@ __mts_tasks McpTaskStore h → ( Vec McpTask ) { ^ . ( shared_ptr [McpTaskStoreImpl] . h ctl ) tasks }

@ mcp_task_store_new → McpTaskStore {
    ^ @ McpTaskStore { ( shared_new [McpTaskStoreImpl] @ McpTaskStoreImpl { ( vec_new [McpTask] ) ( vec_new [( Vec McpTask )] ) -1 ( mutex_new ) } ) }
}

// The store's lock, and a task's (the same one).
@ __mts_mu McpTaskStore h → Mutex { ^ ( Mutex_share . ( shared_ptr [McpTaskStoreImpl] . h ctl ) mu ) }

@ __mt_mu McpTask h → Mutex { ^ ( Mutex_share . ( __mt_ptr h ) mu ) }

// Hard cap on retained tasks. Every task holds its arguments and its
// final result, so an unbounded store is a memory sink for a server
// whose clients never poll. At the cap `mcp_task_create` drops the
// oldest TERMINAL task (its result is already deliverable, and a client
// that never polled has forfeited it); if every task is still live the
// oldest one goes, since it is the closest to its TTL either way.
@ mcp_task_store_max → i { ^ 2048 }

@ mcp_task_store_count McpTaskStore store → i {
    : Mutex m ( __mts_mu store )
    ( mutex_lock m )
    : i n ( vec_len [McpTask] ( __mts_tasks store ) )
    ( mutex_unlock m )
    ^ n
}

// The k-th task in place, 0 <= k < count (the lock held; good while the
// list keeps it).
@ __mcp_task_at McpTaskStore store i k → *McpTaskImpl {
    ^ ( __mt_ptr ( vec_at [McpTask] ( __mts_tasks store ) k ) )
}

// A handle on the k-th task (the lock held), F when out of range.
@ __mcp_task_share_at McpTaskStore store i k → ?McpTask {
    ?? ( vec_get [McpTask] ( __mts_tasks store ) k ) {
        T b → { ^ @ ?McpTask { T ( McpTask_share b ) } }
        F → { ^ @ ?McpTask { F } }
    }
}

// Drop the k-th task from the list (and with it the task, unless a
// handle still holds it).
@ __mcp_task_remove McpTaskStore store i k → v {
    ?? ( vec_remove [McpTask] ( __mts_tasks store ) k ) {
        T gone → {
            : s id ( mcp_task_id gone )
            : ( Vec McpTask ) b ( vec_at [( Vec McpTask )] . ( __mts_ptr store ) buckets ( __mts_bucket store id ) )
            : ~ i at 0
            ~ && < at ( vec_len [McpTask] b ) == 0 ( nurl_str_eq ( mcp_task_id ( vec_at [McpTask] b at ) ) id ) { = at + at 1 }
            : ?McpTask _t ( vec_remove [McpTask] b at )
        }
        F _ → {}
    }
}

// Index of the eviction victim: the oldest terminal task, else index 0.
@ __mcp_task_victim McpTaskStore store → i {
    : i n ( vec_len [McpTask] ( __mts_tasks store ) )
    : ~ i k 0
    ~ < k n {
        : *McpTaskImpl t ( __mcp_task_at store k )
        ? ( mcp_task_status_is_terminal . t status ) { ^ k } {}
        = k + k 1
    }
    ^ 0
}

// CONSUMES `args`. `ttl_ms` < 0 means unlimited; `poll_ms` <= 0 omits
// the polling hint. Returns a handle on the new task.
@ mcp_task_create McpTaskStore store s method s tool sink Json args i ttl_ms i poll_ms → McpTask {
    : Mutex m ( __mts_mu store )
    ( mutex_lock m )
    : McpTask t ( __mcp_task_create_l store method tool args ttl_ms poll_ms )
    ( mutex_unlock m )
    ^ t
}

@ __mcp_task_create_l McpTaskStore store s method s tool sink Json args i ttl_ms i poll_ms → McpTask {
    ? >= ( vec_len [McpTask] ( __mts_tasks store ) ) ( mcp_task_store_max ) {
        ( __mcp_task_remove store ( __mcp_task_victim store ) )
    } {}
    : i now ( now_ms )
    // 16 CSPRNG bytes → 32 hex chars. The spec treats a task id as a
    // bearer token for server-side state, so it must not be guessable.
    : McpTask t @ McpTask { ( shared_new [McpTaskImpl] @ McpTaskImpl {
            ( rand_hex_str 16 ) mcp_task_working ( string_new ) now now ttl_ms poll_ms
            ( string_from method ) ( string_from tool ) args
            ( json_null ) ( json_null ) ( json_obj_new ) ( json_obj_new ) 0 0 ( __mts_mu store )
        } ) }
    ( __mts_buckets_grow store )
    ( __mts_into_bucket store t )
    ( vec_push [McpTask] ( __mts_tasks store ) ( McpTask_share t ) )
    : *McpTaskStoreImpl p ( __mts_ptr store )
    = . p lapse_ms ( __mcp_task_sooner . p lapse_ms ( __mcp_task_ends ( __mt_ptr t ) ) )
    ^ t
}

// The k-th retained task, F when out of range. Order is unspecified and
// changes as tasks are swept — this is for a server sweeping its own
// live tasks (advancing jobs, pushing notifications), not for paging.
@ mcp_task_nth McpTaskStore store i k → ?McpTask {
    : Mutex m ( __mts_mu store )
    ( mutex_lock m )
    : ?McpTask t ( __mcp_task_share_at store k )
    ( mutex_unlock m )
    ^ t
}

@ mcp_task_find McpTaskStore store s id → ?McpTask {
    : Mutex m ( __mts_mu store )
    ( mutex_lock m )
    : ?McpTask t ( __mcp_task_find_l store id )
    ( mutex_unlock m )
    ^ t
}

// The task with this id (the lock held). An id is a bearer token, and how long
// a lookup takes says nothing of how much of a guessed one matched a real one:
// which bucket it looks in hangs on a key of the process's own, and the ids
// there are compared in constant time (std/subtle.nu).
@ __mcp_task_find_l McpTaskStore store s id → ?McpTask {
    : ( Vec ( Vec McpTask ) ) bs . ( __mts_ptr store ) buckets
    ? == ( vec_len [( Vec McpTask )] bs ) 0 { ^ @ ?McpTask { F } } {}
    : ( Vec McpTask ) b ( vec_at [( Vec McpTask )] bs ( __mts_bucket store id ) )
    ~ t b { ? ( constant_time_eq ( mcp_task_id t ) id ) { ^ @ ?McpTask { T ( McpTask_share t ) } } {} }
    ^ @ ?McpTask { F }
}

// A task with a finite TTL is discardable once `createdAt + ttlMs` has
// elapsed. The spec lets the server mark it failed and delete it at any
// point after that; this store deletes.
@ __mcp_task_expired * McpTaskImpl t i now → b {
    : i ends ( __mcp_task_ends t )
    ^ && >= ends 0 > now ends
}

// The last moment the task may still be asked for; -1 when it has no TTL.
@ __mcp_task_ends * McpTaskImpl t → i {
    ? < . t ttl_ms 0 { ^ -1 } {}
    : i ends + . t created_ms . t ttl_ms
    ^ ? < ends 0 0x7FFFFFFFFFFFFFFF ends
}

// The earlier of two such moments.
@ __mcp_task_sooner i a i b → i { ^ ? || < a 0 && >= b 0 < b a b a }

// Drop every expired task. Returns how many were dropped. Handlers call
// this before a lookup so an expired id reads as unknown.
@ mcp_task_store_sweep McpTaskStore store i now → i {
    : Mutex m ( __mts_mu store )
    ( mutex_lock m )
    : i n ( __mcp_task_store_sweep_l store now )
    ( mutex_unlock m )
    ^ n
}

@ __mcp_task_store_sweep_l McpTaskStore store i now → i {
    : *McpTaskStoreImpl p ( __mts_ptr store )
    ? || < . p lapse_ms 0 <= now . p lapse_ms { ^ 0 } {}
    : ~ i lapse -1
    : ~ i dropped 0
    : ~ i k 0
    ~ < k ( vec_len [McpTask] ( __mts_tasks store ) ) {
        ? ( __mcp_task_expired ( __mcp_task_at store k ) now ) {
            ( __mcp_task_remove store k )
            = dropped + dropped 1
        } {
            = lapse ( __mcp_task_sooner lapse ( __mcp_task_ends ( __mcp_task_at store k ) ) )
            = k + k 1
        }
    }
    = . p lapse_ms lapse
    ^ dropped
}

// Let go of `store` now rather than at the end of its owner's scope.
@ mcp_task_store_free sink McpTaskStore store → v {}

// ── Task accessors ──────────────────────────────────────────────────

@ mcp_task_id McpTask t → s { ^ ( string_data . ( __mt_ptr t ) id ) }

@ mcp_task_status McpTask t → i {
    : Mutex m ( __mt_mu t )
    ( mutex_lock m )
    : i st . ( __mt_ptr t ) status
    ( mutex_unlock m )
    ^ st
}

@ mcp_task_tool McpTask t → s { ^ ( string_data . ( __mt_ptr t ) tool ) }

@ mcp_task_method McpTask t → s { ^ ( string_data . ( __mt_ptr t ) method ) }

// BORROWED — the task still owns it. Clone before keeping it.
@ mcp_task_args McpTask t → Json { ^ . ( __mt_ptr t ) args }

@ mcp_task_link McpTask t → i {
    : Mutex m ( __mt_mu t )
    ( mutex_lock m )
    : i l . ( __mt_ptr t ) link
    ( mutex_unlock m )
    ^ l
}

@ mcp_task_set_link McpTask t i v → v {
    : Mutex m ( __mt_mu t )
    ( mutex_lock m )
    : *McpTaskImpl p ( __mt_ptr t )
    = . p link v
    ( mutex_unlock m )
}

// Cancellation is COOPERATIVE: `tasks/cancel` records intent and acks;
// the server polls this flag and decides whether and when to stop.
@ mcp_task_cancel_requested McpTask t → b {
    : Mutex m ( __mt_mu t )
    ( mutex_lock m )
    : b r == . ( __mt_ptr t ) cancel_req 1
    ( mutex_unlock m )
    ^ r
}

@ mcp_task_request_cancel McpTask t → v {
    : Mutex m ( __mt_mu t )
    ( mutex_lock m )
    : *McpTaskImpl p ( __mt_ptr t )
    = . p cancel_req 1
    ( mutex_unlock m )
}

// ── Task state transitions ──────────────────────────────────────────

@ __mcp_task_touch * McpTaskImpl t → v { = . t updated_ms ( now_ms ) }

// A field the record replaces is taken out of it first and dropped here:
// a store through the task pointer does not release what it overwrites.
@ __mcp_task_set_message * McpTaskImpl t s msg → v {
    = . t status_message ( string_from msg )
}

@ __mcp_task_set_input_requests * McpTaskImpl t sink Json requests → v {
    = . t input_requests requests
}

// Replace the status message without touching the status — a progress
// description for a long-running "working" task.
@ mcp_task_set_message McpTask t s msg → v {
    : Mutex m ( __mt_mu t )
    ( mutex_lock m )
    : *McpTaskImpl p ( __mt_ptr t )
    ( __mcp_task_set_message p msg )
    ( __mcp_task_touch p )
    ( mutex_unlock m )
}

@ mcp_task_set_working McpTask t s msg → v {
    : Mutex m ( __mt_mu t )
    ( mutex_lock m )
    : *McpTaskImpl p ( __mt_ptr t )
    = . p status mcp_task_working
    ( __mcp_task_set_message p msg )
    ( __mcp_task_touch p )
    ( mutex_unlock m )
}

// CONSUMES `result` — the CallToolResult the original request would
// have returned. A tool-level failure (isError: true) is still a
// COMPLETED task: `failed` is reserved for JSON-RPC protocol faults.
@ mcp_task_complete McpTask t sink Json result → v {
    : Mutex m ( __mt_mu t )
    ( mutex_lock m )
    : *McpTaskImpl p ( __mt_ptr t )
    = . p status mcp_task_completed
    = . p result result
    // A completed task has nothing outstanding.
    ( __mcp_task_set_input_requests p ( json_obj_new ) )
    ( __mcp_task_touch p )
    ( mutex_unlock m )
}

// CONSUMES `error` — a JSON-RPC error object ({code, message[, data]}).
@ mcp_task_fail_error McpTask t sink Json error → v {
    : Mutex m ( __mt_mu t )
    ( mutex_lock m )
    ( __mcp_task_fail_error_l ( __mt_ptr t ) error )
    ( mutex_unlock m )
}

@ __mcp_task_fail_error_l * McpTaskImpl t sink Json error → v {
    = . t status mcp_task_failed
    = . t error error
    ( __mcp_task_set_input_requests t ( json_obj_new ) )
    ( __mcp_task_touch t )
}

// Fail with a JSON-RPC error built from code + message. The message
// also becomes the statusMessage, which the spec says SHOULD carry
// diagnostic information on a failed task.
@ mcp_task_fail McpTask t i code s message → v {
    : Json err ( json_obj_new )
    ( json_obj_set err `code` ( json_int code ) )
    ( json_obj_set err `message` ( json_str_lit message ) )
    : Mutex m ( __mt_mu t )
    ( mutex_lock m )
    : *McpTaskImpl p ( __mt_ptr t )
    ( __mcp_task_set_message p message )
    ( __mcp_task_fail_error_l p err )
    ( mutex_unlock m )
}

@ mcp_task_cancel McpTask t → v {
    : Mutex m ( __mt_mu t )
    ( mutex_lock m )
    : *McpTaskImpl p ( __mt_ptr t )
    = . p status mcp_task_cancelled
    = . p cancel_req 1
    ( __mcp_task_set_input_requests p ( json_obj_new ) )
    ( __mcp_task_touch p )
    ( mutex_unlock m )
}

// CONSUMES `requests` — a JObj of outstanding server→client requests
// keyed by identifiers unique over the task's lifetime (the spec
// forbids reusing a key once its response has been delivered). Moves
// the task to input_required.
@ mcp_task_request_input McpTask t sink Json requests → v {
    : Mutex m ( __mt_mu t )
    ( mutex_lock m )
    : *McpTaskImpl p ( __mt_ptr t )
    = . p status mcp_task_input_required
    ( __mcp_task_set_input_requests p requests )
    ( __mcp_task_touch p )
    ( mutex_unlock m )
}

// Merge one tasks/update payload into the pending responses (the lock
// held: mcp_tasks_handle_update). CONSUMES
// `responses`. Keys that are not currently outstanding are IGNORED, per
// the spec — that covers keys never issued, already-answered keys and
// superseded ones, and it is what makes duplicate client updates safe.
@ __mcp_task_put_input_responses * McpTaskImpl t sink Json responses → i {
    : ~ i taken 0
    : ( Vec String ) keys ( json_obj_keys responses )
    : i n ( vec_len [String] keys )
    : ~ i k 0
    ~ < k n {
        : ?String ko ( vec_get [String] keys k )
        ?? ko {
            T ks → {
                : s key ( string_data ks )
                ? ( json_obj_has . t input_requests key ) {
                    : ?Json vo ( json_obj_get responses key )
                    ?? vo {
                        T vv → {
                            ( json_obj_set . t input_responses key ( json_clone vv ) )
                            = taken + taken 1
                        }
                        F _ → {}
                    }
                } {}
            }
            F → {}
        }
        = k + k 1
    }
    ( __mcp_task_touch t )
    ^ taken
}

// Collect the responses delivered so far and clear the slot. None when
// nothing has arrived. The server calls this from its own scheduler,
// applies the answers, and moves the task back to working.
@ mcp_task_take_input_responses McpTask t → ?Json {
    : Mutex m ( __mt_mu t )
    ( mutex_lock m )
    : *McpTaskImpl p ( __mt_ptr t )
    : ( Vec String ) keys ( json_obj_keys . p input_responses )
    // The responses leave the task (an empty object left behind): the
    // caller owns them.
    : ?Json out ? == ( vec_len [String] keys ) 0 @ ?Json { F @ Json { JNull } } @ ?Json { T ( mem_replace [Json] . p input_responses ( json_obj_new ) ) }
    ( mutex_unlock m )
    ^ out
}

// ── Wire shapes ─────────────────────────────────────────────────────

@ __mcp_task_iso i ms → String {
    ^ ( time_format_iso ( time_from_unix / ms 1000 ) )
}

// The DetailedTask body: the common Task fields plus the status-specific
// payload (result / error / inputRequests). This is what `tasks/get`
// returns and what a `notifications/tasks` notification carries — the
// spec requires them to be identical.
@ mcp_task_detail McpTask t → Json {
    : Mutex m ( __mt_mu t )
    ( mutex_lock m )
    : Json o ( __mcp_task_detail_l ( __mt_ptr t ) )
    ( mutex_unlock m )
    ^ o
}

@ __mcp_task_detail_l * McpTaskImpl t → Json {
    : Json o ( json_obj_new )
    ( json_obj_set o `taskId` ( json_str_lit ( string_data . t id ) ) )
    ( json_obj_set o `status` ( json_str_lit ( mcp_task_status_name . t status ) ) )
    ? > ( string_len . t status_message ) 0 {
        ( json_obj_set o `statusMessage` ( json_str_lit ( string_data . t status_message ) ) )
    } {}
    : String c ( __mcp_task_iso . t created_ms )
    ( json_obj_set o `createdAt` ( json_str_lit ( string_data c ) ) )
    : String u ( __mcp_task_iso . t updated_ms )
    ( json_obj_set o `lastUpdatedAt` ( json_str_lit ( string_data u ) ) )
    ? < . t ttl_ms 0 {
        ( json_obj_set o `ttlMs` ( json_null ) )
    } {
        ( json_obj_set o `ttlMs` ( json_int . t ttl_ms ) )
    }
    ? > . t poll_ms 0 {
        ( json_obj_set o `pollIntervalMs` ( json_int . t poll_ms ) )
    } {}
    ? == . t status mcp_task_completed {
        ( json_obj_set o `result` ( json_clone . t result ) )
    } {}
    ? == . t status mcp_task_failed {
        ( json_obj_set o `error` ( json_clone . t error ) )
    } {}
    ? == . t status mcp_task_input_required {
        ( json_obj_set o `inputRequests` ( json_clone . t input_requests ) )
    } {}
    ^ o
}

// CreateTaskResult — what a task-augmented `tools/call` returns instead
// of a CallToolResult. `resultType` is set here to "task"; the central
// injection in `mcp_response_result` only fills in "complete" when the
// field is absent, so wrapping this in the usual envelope is safe.
@ mcp_task_create_result McpTask t → Json {
    : Json o ( mcp_task_detail t )
    ( json_obj_set o `resultType` ( json_str_lit `task` ) )
    ^ o
}

@ mcp_task_notification McpTask t → Json {
    ^ ( mcp_notification `notifications/tasks` ( mcp_task_detail t ) )
}

// `subscriptions/listen` params → the task ids the client wants status
// notifications for (`params.notifications.taskIds`). Owned Vec.
@ mcp_tasks_listen_ids Json params → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : ?Json n ( json_obj_get params `notifications` )
    ?? n {
        T nv → {
            : ?Json ids ( json_obj_get nv `taskIds` )
            ?? ids {
                T av → {
                    : i len ( json_arr_len av )
                    : ~ i k 0
                    ~ < k len {
                        : ?Json e ( json_arr_get av k )
                        ?? e {
                            T ev → {
                                : s sv ( json_as_str ev )
                                ? > ( nurl_str_len sv ) 0 {
                                    ( vec_push [String] out ( string_from sv ) )
                                } {}
                            }
                            F _ → {}
                        }
                        = k + k 1
                    }
                }
                F _ → {}
            }
        }
        F _ → {}
    }
    ^ out
}

// The `notifications/subscriptions/acknowledged` reply listing the task
// ids the server agreed to push status for. CONSUMES `ids`.
@ mcp_tasks_subscribed_notification sink ( Vec String ) ids → Json {
    : Json arr ( json_arr_new )
    : i n ( vec_len [String] ids )
    : ~ i k 0
    ~ < k n {
        : ?String e ( vec_get [String] ids k )
        ?? e { T sv → ( json_arr_push arr ( json_str_lit ( string_data sv ) ) ) F → {} }
        = k + k 1
    }
    : Json notifications ( json_obj_new )
    ( json_obj_set notifications `taskIds` arr )
    : Json params ( json_obj_new )
    ( json_obj_set params `notifications` notifications )
    ^ ( mcp_notification `notifications/subscriptions/acknowledged` params )
}

// ── Request handlers ────────────────────────────────────────────────

@ mcp_tasks_is_method s method → b {
    ? != 0 ( nurl_str_eq method `tasks/get` ) { ^ T } {}
    ? != 0 ( nurl_str_eq method `tasks/update` ) { ^ T } {}
    ? != 0 ( nurl_str_eq method `tasks/cancel` ) { ^ T } {}
    ^ F
}

@ __mcp_tasks_param_id Json params → s {
    : ?Json t ( json_obj_get params `taskId` )
    ?? t { T j → { ^ ( json_as_str j ) } F _ → { ^ `` } }
}

// Sweep expired tasks, then look up (the lock held): F when the
// task is unknown or already expired — the spec explicitly allows
// reporting a purged task as not found.
@ __mcp_tasks_lookup McpTaskStore store Json params → ?McpTask {
    : i _dropped ( __mcp_task_store_sweep_l store ( now_ms ) )
    ^ ( __mcp_task_find_l store ( __mcp_tasks_param_id params ) )
}

// Each handler holds the store's lock for the whole request.
@ mcp_tasks_handle_get McpTaskStore store Json id Json params → Json {
    : Mutex m ( __mts_mu store )
    ( mutex_lock m )
    : Json out ?? ( __mcp_tasks_lookup store params ) {
        T t → ( mcp_response_result id ( __mcp_task_detail_l ( __mt_ptr t ) ) )
        F → ( mcp_task_invalid_id_response id `Failed to retrieve task: task not found or expired` )
    }
    ( mutex_unlock m )
    ^ out
}

// Empty acknowledgement. The ack is eventually consistent: the responses
// are recorded here, and the task's observable status only changes once
// the server's own scheduler picks them up.
@ mcp_tasks_handle_update McpTaskStore store Json id Json params → Json {
    : Mutex m ( __mts_mu store )
    ( mutex_lock m )
    : b known ?? ( __mcp_tasks_lookup store params ) {
        T t → {
            ?? ( json_obj_get params `inputResponses` ) {
                T iv → { : i _taken ( __mcp_task_put_input_responses ( __mt_ptr t ) ( json_clone iv ) ) }
                F _ → {}
            }
            T
        }
        F → F
    }
    ( mutex_unlock m )
    ? ! known {
        ^ ( mcp_task_invalid_id_response id `Failed to update task: task not found or expired` )
    } {}
    ^ ( mcp_response_result id ( json_obj_new ) )
}

// Records intent and acks. The status is NOT forced to cancelled here:
// cancellation is cooperative, and the work may well finish first.
@ mcp_tasks_handle_cancel McpTaskStore store Json id Json params → Json {
    : Mutex m ( __mts_mu store )
    ( mutex_lock m )
    : b known ?? ( __mcp_tasks_lookup store params ) {
        T h → {
            : *McpTaskImpl t ( __mt_ptr h )
            ? ( mcp_task_status_is_terminal . t status ) {} { = . t cancel_req 1 }
            T
        }
        F → F
    }
    ( mutex_unlock m )
    ? ! known {
        ^ ( mcp_task_invalid_id_response id `Failed to cancel task: task not found or expired` )
    } {}
    ^ ( mcp_response_result id ( json_obj_new ) )
}

// The whole `tasks/*` surface: None when `method` is not one of them,
// otherwise the capability gate (-32003 for a client that did not
// declare the extension on this request) and the matching handler.
@ mcp_tasks_dispatch McpTaskStore store Json req Json id s method → ?Json {
    ? ( mcp_tasks_is_method method ) {} { ^ @ ?Json { F @ Json { JNull } } }
    ? ( mcp_request_declares_tasks req ) {} {
        ^ @ ?Json { T ( mcp_tasks_missing_capability_response id ) }
    }
    : ?Json po ( json_obj_get req `params` )
    : Json params ?? po {
        T pv → ( json_clone pv )
        F → ( json_obj_new )
    }
    : ~ Json out ( json_null )
    ? != 0 ( nurl_str_eq method `tasks/get` ) {
        = out ( mcp_tasks_handle_get store id params )
    } {
        ? != 0 ( nurl_str_eq method `tasks/update` ) {
            = out ( mcp_tasks_handle_update store id params )
        } {
            = out ( mcp_tasks_handle_cancel store id params )
        }
    }
    ^ @ ?Json { T out }
}
