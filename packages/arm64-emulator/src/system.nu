// src/system.nu — the multi-process run loop.
//
// system_run owns every live process. One machine is "current" (a
// local); the rest wait in `rest`. A turn: normalize the current
// thread (machine_schedule switches to a runnable parked thread,
// resumes a poller when this is the only live machine, or leaves the
// thread parked when other processes are alive), then step while the
// machine runs and its current thread is runnable. When the turn ends
// (machine stopped or current thread parked), drain the machine's
// spawned fork children into the waiting list, record exits in the
// shared process table, and pick the next runnable machine.
//
// When nothing anywhere is runnable, the idle scan resumes PC-rewound
// waiters (ppoll/wait4/pipe read/pipe write) whose generation counter
// moved — a re-executed wait re-checks the then-current state, so
// there is no livelock and no missed wakeup — else sleeps to the
// earliest cross-machine deadline and wakes that thread with
// -ETIMEDOUT, else stops the system with the named `all threads
// blocked` reason. Single-process runs degenerate to the old
// machine_run behavior (the flags default F and the gating in
// machine_schedule keeps every path identical).

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/time.nu`
$ `cpu.nu`
$ `mem.nu`
$ `machine.nu`
$ `signal.nu`
$ `linux.nu`
$ `interp.nu`

// Can this machine make progress right now: still running, and
// either its current thread or a parked thread is runnable?
@ system_runnable Machine m → b {
    // one that a signal has ended while it waited: its turn records that
    ? ! ( machine_running m ) { ^ T } {}
    ? == . . m cpu tstate 0 { ^ T } {}
    : ~ i k 0
    ~ < k ( vec_len [Cpu] . m parked ) {
        : ~ i st 2
        ?? ( vec_get [Cpu] . m parked k ) {
            F → {}
            T c → { = st . c tstate }
        }
        ? == st 0 { ^ T } {}
        = k + k 1
    }
    ^ F
}

@ system_any_runnable ( Vec Machine ) rest → b {
    : ~ i k 0
    ~ < k ( vec_len [Machine] rest ) {
        ?? ( vec_get [Machine] rest k ) {
            F → {}
            T fm → { ? ( system_runnable fm ) { ^ T } {} }
        }
        = k + k 1
    }
    ^ F
}

@ system_any_live ( Vec Machine ) rest → b {
    : ~ i k 0
    ~ < k ( vec_len [Machine] rest ) {
        ?? ( vec_get [Machine] rest k ) {
            F → {}
            T fm → { ? ( machine_running fm ) { ^ T } {} }
        }
        = k + k 1
    }
    ^ F
}

// The wait ops that park with the PC rewound to the svc: resuming
// them re-executes the syscall, which re-checks the current state.
// (futex/eventfd waiters keep pend_op 0/1 and are woken by targeted
// wakeups or deadlines instead — cross-process they cannot be woken,
// since processes share no memory.)
@ system_rewindable i pend_op → b {
    ^ ( cpu_rewindable pend_op )
}

// Resume every PC-rewound waiter in this machine whose generation
// counter moved. Returns how many were resumed.
@ system_resume_waiters inout Machine m i ev → i {
    : ~ i n 0
    ? & == . . m cpu tstate 1 ( system_rewindable . . m cpu pend_op ) {
        ? != . . m cpu wait_ev ev {
            = . . m cpu tstate 0
            = n + n 1
        } {}
    } {}
    : ~ i k 0
    ~ < k ( vec_len [Cpu] . m parked ) {
        ( vec_update [Cpu] . m parked k \ inout Cpu c → v {
            ? & == . c tstate 1 ( system_rewindable . c pend_op ) {
                ? != . c wait_ev ev {
                    = . c tstate 0
                    = n + n 1
                } {}
            } {}
        } )
        = k + k 1
    }
    ^ n
}

// The shared generation counter, read through any machine's share.
@ system_ev ( Vec Machine ) rest → i {
    : ~ i ev 0
    ?? ( vec_get [Machine] rest 0 ) {
        F → {}
        T fm → { = ev ( sys_ev fm ) }
    }
    ^ ev
}

// The earliest future deadline among all parked threads, 0 when none.
@ system_earliest_deadline ( Vec Machine ) rest → i {
    : ~ i earliest 0
    : ~ i k 0
    ~ < k ( vec_len [Machine] rest ) {
        ?? ( vec_get [Machine] rest k ) {
            F → {}
            T fm → {
                : ~ i dl . . fm cpu wait_deadline
                ? & & == . . fm cpu tstate 1 != dl 0 | == earliest 0 < dl earliest { = earliest dl } {}
                : i alarm . . fm signals alarm_at
                ? & != alarm 0 | == earliest 0 < alarm earliest { = earliest alarm } {}
                : ~ i j 0
                ~ < j ( vec_len [Cpu] . fm parked ) {
                    ?? ( vec_get [Cpu] . fm parked j ) {
                        F → {}
                        T c → {
                            : i d . c wait_deadline
                            ? & & == . c tstate 1 != d 0 | == earliest 0 < d earliest { = earliest d } {}
                        }
                    }
                    = j + j 1
                }
            }
        }
        = k + k 1
    }
    ^ earliest
}

// Wake the earliest DUE timed waiter across all machines with
// -ETIMEDOUT (110), mirroring machine_wake_due. Returns T when one
// was woken.
@ system_wake_due inout ( Vec Machine ) rest → b {
    : i now ( now_ms )
    // find the machine holding the earliest due deadline
    : ~ i best -1
    : ~ i earliest 0
    : ~ i k 0
    ~ < k ( vec_len [Machine] rest ) {
        ?? ( vec_get [Machine] rest k ) {
            F → {}
            T fm → {
                : ~ i dl . . fm cpu wait_deadline
                ? & & & == . . fm cpu tstate 1 != dl 0 <= dl now | == best -1 < dl earliest {
                    = best k
                    = earliest dl
                } {}
                : ~ i j 0
                ~ < j ( vec_len [Cpu] . fm parked ) {
                    ?? ( vec_get [Cpu] . fm parked j ) {
                        F → {}
                        T c → {
                            : i d . c wait_deadline
                            ? & & & == . c tstate 1 != d 0 <= d now | == best -1 < d earliest {
                                = best k
                                = earliest d
                            } {}
                        }
                    }
                    = j + j 1
                }
            }
        }
        = k + k 1
    }
    ? == best -1 { ^ F } {}
    ?? ( vec_remove [Machine] rest best ) {
        F → {}
        T moved → {
            : ~ Machine fm moved
            // wake the due thread: the current one first, then the
            // first due parked one
            : ~ b woke F
            ? & & == . . fm cpu tstate 1 != . . fm cpu wait_deadline 0 <= . . fm cpu wait_deadline now {
                = . . fm cpu tstate 0
                = . . fm cpu wait_deadline 0
                = . . fm cpu wait_addr -1
                ? ! ( cpu_rewindable . . fm cpu pend_op ) {
                    ( cpu_timed_out . fm cpu )
                } {}
                = woke T
            } {}
            ? ! woke {
                : ~ i j 0
                ~ & < j ( vec_len [Cpu] . fm parked ) ! woke {
                    ( vec_update [Cpu] . fm parked j \ inout Cpu c → v {
                        ? & & & == . c tstate 1 != . c wait_deadline 0 <= . c wait_deadline now ! woke {
                            = . c tstate 0
                            = . c wait_deadline 0
                            = . c wait_addr -1
                            ? ! ( cpu_rewindable . c pend_op ) {
                                ( cpu_timed_out c )
                            } {}
                            = woke T
                        } {}
                    } )
                    = j + j 1
                }
            } {}
            ( vec_insert [Machine] rest best fm )
        }
    }
    ^ T
}

// Make runnable whoever waited for something that has happened: a change of
// the shared state, or a time.
@ system_wake inout ( Vec Machine ) rest → v {
    : i ev ( system_ev rest )
    : ~ i k 0
    ~ < k ( vec_len [Machine] rest ) {
        // the F arm is unreachable, as in system_run
        : ~ Machine fm ?? ( vec_remove [Machine] rest k ) {
            F → ( machine_new 4096 0 F )
            T v → v
        }
        : i n ( system_resume_waiters fm ev )
        ( signals_deliver fm )
        ( vec_insert [Machine] rest k fm )
        = k + k 1
    }
    : i dl ( system_earliest_deadline rest )
    ? & != dl 0 <= dl ( now_ms ) { : b woke ( system_wake_due rest ) } {}
}

// The idle scan: resume generation-moved waiters, else sleep to the
// earliest deadline and wake it. Returns T when something was resumed
// or woken (the loop continues), F on a genuine deadlock.
@ system_idle inout ( Vec Machine ) rest → b {
    : i ev ( system_ev rest )
    : ~ i resumed 0
    : ~ i k 0
    ~ < k ( vec_len [Machine] rest ) {
        ?? ( vec_remove [Machine] rest k ) {
            F → {}
            T moved → {
                : ~ Machine fm moved
                = resumed + resumed ( system_resume_waiters fm ev )
                ( vec_insert [Machine] rest k fm )
            }
        }
        = k + k 1
    }
    ? > resumed 0 { ^ T } {}
    : i dl ( system_earliest_deadline rest )
    ? != dl 0 {
        : i now ( now_ms )
        ? > dl now { ( sleep_ms - dl now ) } {}
        // with only an alarm due, the next look at the signals wakes somebody
        : b woke ( system_wake_due rest )
        ^ T
    } {}
    ^ F
}

// Record a process exit in the shared table, bump the generation
// counter (wait4 parkers and pipe EOF readers wake), and close every
// fd (pipe end counts, socket handles).
@ system_record_exit inout Machine m → v {
    ( shared_drop m 0 . . m mem size )
    : i my_pid . m pid
    : i code . m exit_code
    ( locked_update [SysState] . m sys \ inout SysState s → v {
        : ~ i k 0
        ~ < k ( vec_len [ProcEntry] . s procs ) {
            ( vec_update [ProcEntry] . s procs k \ inout ProcEntry e → v {
                ? == . e pid my_pid {
                    = . e state 1
                    = . e exit_code code
                } {}
            } )
            = k + k 1
        }
    } )
    // its parent hears of it
    : i parent ( locked_apply [SysState i] . m sys \ inout SysState s → i {
        : ~ i p 0
        : ~ i k 0
        ~ < k ( vec_len [ProcEntry] . s procs ) {
            : ProcEntry e ( vec_at [ProcEntry] . s procs k )
            ? & == . e pid my_pid != . e xsignal 0 { = p | << . e ppid 8 . e xsignal } {}
            = k + k 1
        }
        ^ p
    } )
    ? != parent 0 { : b told ( signal_process m >> parent 8 & parent 255 ) } {}
    ( sys_bump m )
    : ~ i k 0
    ~ < k ( vec_len [GuestFd] . m fds ) {
        : ~ i kind -1
        ?? ( vec_get [GuestFd] . m fds k ) {
            F → {}
            T f → { = kind . f kind }
        }
        ? | != kind -1 != kind 0 { : i r ( fd_close m k ) } {}
        = k + k 1
    }
}

// what the processes that still live have written through mapped files
@ system_settle inout ( Vec Machine ) rest → v {
    : ~ i k 0
    ~ < k ( vec_len [Machine] rest ) {
        ( vec_update [Machine] rest k \ inout Machine p → v { ( shared_sync p ) } )
        = k + k 1
    }
}

// The last chance for what the host has not taken yet. T, and a line about it,
// when it does not take it now either.
@ system_lost Machine m → b {
    : i n ( bodies_sync m )
    ? == n 0 { ^ F } {}
    ( nurl_eprintln ( nurl_str_cat `arm64-emulator: files whose last changes could not be written: ` ( nurl_str_int n ) ) )
    ^ T
}

// Merge a dead child's capture buffers into the root process (pid 1)
// so in-memory tests see everything the guest wrote to fd 1/2.
@ system_merge_output inout ( Vec Machine ) rest inout Machine child → v {
    : ~ i k 0
    ~ < k ( vec_len [Machine] rest ) {
        ?? ( vec_get [Machine] rest k ) {
            F → {}
            T fm → {
                ? == . fm pid 1 {
                    ?? ( vec_remove [Machine] rest k ) {
                        F → {}
                        T rmov → {
                            : ~ Machine root rmov
                            ( vec_extend [u] . root out . child out )
                            ( vec_extend [u] . root err . child err )
                            ( vec_insert [Machine] rest k root )
                        }
                    }
                } {}
            }
        }
        = k + k 1
    }
}

// Report an abnormal stop (anything but a clean exit) the way
// run_program always has.
@ system_report inout Machine m b stats i total → v {
    ( machine_report m )
    ? stats {
        ( nurl_eprintln ( nurl_str_cat `arm64-emulator: stats: ` ( nurl_str_cat ( nurl_str_int total ) ` instructions` ) ) )
    } {}
    : String why ( string_new )
    ( string_push_str why `arm64-emulator: stopped: ` )
    ( string_push_str why . m stop )
    ? ( nurl_str_eq . m stop `unknown instruction` ) {
        ( string_push_str why ` (word ` )
        ( em_hex why . m bad_word )
        ( string_push_char why 41 )
    } {}
    ? ( mem_faulted . m mem ) {
        ( string_push_str why ` at address ` )
        ( string_push_str why ( nurl_str_int . . m mem fault_addr ) )
    } {}
    ( string_push_str why ` after ` )
    ( string_push_int why total )
    ( string_push_str why ` instructions` )
    ( nurl_eprintln ( string_data why ) )
}

// The multi-process run loop. Returns the root process's exit code;
// reports and returns 1 on any abnormal stop in any process.
//
// Every live machine waits in `rest`. A turn picks a runnable one and
// binds it with the direct-join spelling `: ~ Machine cur ?? ( vec_remove
// ... ) { F → … T v → v }` — the only binding form NURL accepts as an
// OWNER (a sink-param binding, an arm-payload rebind, and any assignment
// of a join payload into an outer binding all only LEND, and a lent
// binding cannot be handed to a replacing inout like machine_schedule /
// machine_step, which move fields out of their argument). The F arm is
// unreachable (pick was scanned in range) and yields a throwaway machine.
@ system_run sink Machine first b stats → i {
    // what the first was given is for all of them together
    : ~ i fuel . first fuel
    : ~ ( Vec Machine ) rest ( vec_new [Machine] )
    ( vec_push [Machine] rest first )
    : ~ i exit_code 0
    : i given fuel
    : ~ i total 0  // instructions, of all processes
    : ~ b done F
    : ~ b failed F
    ~ ! done {
        // a machine that ran out its slice leaves the others waiting for
        // the clock and for each other: see to them before the next turn
        ( system_wake rest )
        // pick the next runnable machine
        : ~ i pick -1
        : ~ i k 0
        ~ & < k ( vec_len [Machine] rest ) == pick -1 {
            ?? ( vec_get [Machine] rest k ) {
                F → {}
                T fm → { ? ( system_runnable fm ) { = pick k } {} }
            }
            = k + k 1
        }
        ? >= pick 0 {
            : ~ Machine cur ?? ( vec_remove [Machine] rest pick ) {
                F → ( machine_new 4096 0 F )
                T v → v
            }
            = . cur multi T
            // can another process run / is another process alive?
            = . cur other_runnable ( system_any_runnable rest )
            = . cur others_live ( system_any_live rest )
            = . cur fuel fuel
            ( dirs_follow cur )
            // normalize the current thread, then run the turn
            ( signals_deliver cur )
            ( machine_schedule cur )
            : ~ i slice TIME_SLICE
            ~ & > slice 0 & ( machine_running cur ) == . . cur cpu tstate 0 {
                ( machine_step cur )
                = slice - slice 1
                ? & != . . cur cpu tstate 0 ( machine_running cur ) { ( machine_schedule cur ) } {}
                ? | == slice 0 . cur yielded {
                    = . cur yielded F
                    ( signals_deliver cur )
                    ( machine_rotate cur )
                    // others may want the turn; alone it goes on
                    = slice ? ( machine_alone cur ) TIME_SLICE 0
                } {}
            }
            = fuel . cur fuel
            = total - given fuel
            // drain fork children into the waiting list
            : ( Vec Machine ) kids . cur spawned
            = . cur spawned ( vec_new [Machine] )
            ~ > ( vec_len [Machine] kids ) 0 {
                ?? ( vec_pop [Machine] kids ) {
                    F → {}
                    T kid → { ( vec_push [Machine] rest kid ) }
                }
            }
            ? ( machine_running cur ) {
                // parked → back to the waiting list. What it wrote through
                // mapped files comes before what the others will write.
                ? > ( vec_len [Machine] rest ) 0 { ( shared_sync cur ) } {}
                ( vec_push [Machine] rest cur )
            } {
                ? ( nurl_str_eq . cur stop `exit` ) {
                    ( system_record_exit cur )
                    ? == . cur pid 1 {
                        = exit_code ? >= . cur exit_code 256 - . cur exit_code 128 . cur exit_code
                        // the others end with it, and what they wrote counts
                        ( system_settle rest )
                        ? & ( system_lost cur ) == exit_code 0 { = exit_code 1 } {}
                        = done T
                    } {
                        ( system_merge_output rest cur )
                    }
                } {
                    ( shared_sync cur )
                    ( system_settle rest )
                    : b lost ( system_lost cur )
                    ( system_report cur stats total )
                    = failed T
                    = done T
                }
            }
        } {
            ? == ( vec_len [Machine] rest ) 0 {
                = done T
            } {
                // nothing runnable anywhere: the idle scan resumes
                // generation-moved waiters or wakes a due deadline;
                // on a genuine deadlock it reports and stops the system
                ? ( system_idle rest ) {
                    // someone was resumed or woken — pick again
                } {
                    ( system_settle rest )
                    ?? ( vec_remove [Machine] rest 0 ) {
                        F → {}
                        T dmoved → {
                            : ~ Machine dead dmoved
                            : b lost ( system_lost dead )
                            = . dead stop `all threads blocked`
                            ( system_report dead stats total )
                            = failed T
                            = done T
                        }
                    }
                }
            }
        }
    }
    ? failed { ^ 1 } {}
    ? stats {
        ( nurl_eprintln ( nurl_str_cat `arm64-emulator: stats: ` ( nurl_str_cat ( nurl_str_int total ) ` instructions` ) ) )
    } {}
    ^ exit_code
}
