// src/signal.nu — signals.
//
// A signal waits in the process (Signals) or in one thread (Cpu.pending) until
// a thread that does not block it is about to run; signals_deliver looks after
// every system call, at the end of a time slice, and when nothing else can
// run. A handler gets the frame Linux builds: siginfo, a ucontext with the
// registers and the vectors, and a return address that leads to rt_sigreturn.
//
// Between processes a signal travels as mail in the shared state.
//
// There are no real-time queues: a signal that waits already is not counted
// twice. A process cannot be stopped and continued.

$ `stdlib/core/vec.nu`
$ `stdlib/std/time.nu`
$ `cpu.nu`
$ `mem.nu`
$ `machine.nu`

: i SIGILL 4
: i SIGTRAP 5
: i SIGKILL 9
: i SIGSEGV 11
: i SIGPIPE 13
: i SIGALRM 14
: i SIGCHLD 17
: i SIGSTOP 19

: i SA_SIGINFO 4
: i SA_ONSTACK 0x08000000
: i SA_RESTART 0x10000000
: i SA_NODEFER 0x40000000
: i SA_RESETHAND -2147483648
: i SA_RESTORER 0x04000000

// siginfo, then the ucontext; within it the mask, the registers and the vectors
: i FRAME_SIZE 4704
: i FRAME_UC 128
: i UC_STACK 16
: i UC_MASK 40
: i UC_REGS 184
: i UC_VECTORS 464
// after the ucontext: the frame record, and code that returns
: i FRAME_RECORD 4688

inline @ sig_bit i sig → i { ^ << 1 - sig 1 }

// stops the process when nothing was said about it?
@ sig_deadly i sig → b { ^ ! | | == sig SIGCHLD == sig 23 | == sig 28 & >= sig 18 <= sig 22 }

// The process ends as if killed: 256 more than the signal's number stands for
// that in the process table.
@ signal_kill inout Machine m i sig → v {
    = . m exit_code + 256 sig
    = . m stop `exit`
}

@ signal_raise inout Machine m i sig → v {
    = . . m signals pending | . . m signals pending ( sig_bit sig )
}

// for one thread; F when there is none by that number
@ signal_thread inout Machine m i tid i sig → b {
    ? == . . m cpu tid tid {
        ? != sig 0 { = . . m cpu pending | . . m cpu pending ( sig_bit sig ) } {}
        ^ T
    } {}
    : ~ b found F
    : ~ i k 0
    ~ < k ( vec_len [Cpu] . m parked ) {
        ( vec_update [Cpu] . m parked k \ inout Cpu c → v {
            ? & == . c tid tid != . c tstate 2 {
                = found T
                ? != sig 0 { = . c pending | . c pending ( sig_bit sig ) } {}
            } {}
        } )
        = k + k 1
    }
    ^ found
}

// to a process by its number; F when there is none
@ signal_process inout Machine m i pid i sig → b {
    ? == pid . m pid {
        ? != sig 0 { ( signal_raise m sig ) } {}
        ^ T
    } {}
    : b there ( locked_apply [SysState b] . m sys \ inout SysState s → b {
        : ~ b live F
        : ~ i k 0
        ~ < k ( vec_len [ProcEntry] . s procs ) {
            : ProcEntry e ( vec_at [ProcEntry] . s procs k )
            ? & == . e pid pid != . e state 2 { = live T } {}
            = k + k 1
        }
        ? & live != sig 0 { ( vec_push [i] . s mail | << pid 8 sig ) } {}
        ^ live
    } )
    ? there { ( sys_bump m ) } {}
    ^ there
}

@ signals_collect inout Machine m → v {
    : i pid . m pid
    : i got ( locked_apply [SysState i] . m sys \ inout SysState s → i {
        ? == ( vec_len [i] . s mail ) 0 { ^ 0 } {}
        : ( Vec i ) rest ( vec_new [i] )
        : ~ i mine 0
        : ~ i k 0
        ~ < k ( vec_len [i] . s mail ) {
            : i x ( vec_at [i] . s mail k )
            ? == >> x 8 pid { = mine | mine ( sig_bit & x 255 ) } { ( vec_push [i] rest x ) }
            = k + k 1
        }
        = . s mail rest
        ^ mine
    } )
    = . . m signals pending | . . m signals pending got
    : i at . . m signals alarm_at
    ? & != at 0 <= at ( now_ms ) {
        ( signal_raise m SIGALRM )
        = . . m signals alarm_at ? > . . m signals alarm_every 0 + ( now_ms ) . . m signals alarm_every 0
    } {}
}

// A call that waited is cut short: it answers EINTR, or with SA_RESTART and a
// call that can be made again it will be.
@ signal_wake inout Machine m b restart → v {
    // one that was woken may still have its call to make again
    ? & != . . m cpu tstate 1 ! ( cpu_rewindable . . m cpu pend_op ) { ^ v } {}
    : i op . . m cpu pend_op
    : b again & >= op 4 <= op 7
    ? & restart again {} {
        ? ( cpu_rewindable op ) { = . . m cpu pc + . . m cpu pc 4 } {}
        : i left . . m cpu pend_buf
        ? & & == op PEND_SLEEP != left 0 ( mem_ok . m mem left 16 ) {
            : i ms - . . m cpu wait_deadline ( now_ms )
            : i rest ? < ms 0 0 ms
            ( mem_w64 . m mem left / rest 1000 )
            ( mem_w64 . m mem + left 8 * % rest 1000 1000000 )
        } {}
        ( cpu_wz . m cpu 0 -4 )
    }
    = . . m cpu tstate 0
    = . . m cpu pend_op 0
    = . . m cpu wait_addr -1
    = . . m cpu wait_fd -1
    = . . m cpu wait_deadline 0
    = . . m cpu poll_until 0
}

// Enter the handler of `sig` on the current thread; F when the frame does not
// fit in memory.
@ signal_enter inout Machine m i sig i fault_addr i code → b {
    : i flags ( vec_at [i] . . m signals flags sig )
    : i handler ( vec_at [i] . . m signals handler sig )
    : i sp0 . . m cpu sp
    : i alt . . m cpu alt_sp
    : i altsize . . m cpu alt_size
    : b onalt & != altsize 0 & >= sp0 alt < sp0 + alt altsize
    : i top ? & & != & flags SA_ONSTACK 0 != altsize 0 ! onalt + alt altsize sp0
    : i sp & - top FRAME_SIZE ~ 15
    ? ! ( mem_zero_ok . m mem sp FRAME_SIZE ) { ^ F } {}
    : i uc + sp FRAME_UC
    ( mem_w32 . m mem sp sig )
    ( mem_w32 . m mem + sp 8 code )
    ( mem_w64 . m mem + sp 16 ? | | == sig SIGSEGV == sig SIGILL == sig SIGTRAP fault_addr | << 1000 32 . m pid )
    ( mem_w64 . m mem + uc UC_STACK alt )
    ( mem_w32 . m mem + + uc UC_STACK 8 ? == altsize 0 2 ? onalt 1 0 )
    ( mem_w64 . m mem + + uc UC_STACK 16 altsize )
    // a call that waited with a mask of its own: the frame keeps the one before,
    // and the handler runs with the call's
    ( mem_w64 . m mem + uc UC_MASK ? != . . m cpu mask_kept -1 . . m cpu mask_kept . . m cpu sigmask )
    = . . m cpu mask_kept -1
    ( mem_w64 . m mem - + uc UC_REGS 8 fault_addr )
    : ~ i k 0
    ~ < k 31 {
        ( mem_w64 . m mem + + uc UC_REGS * k 8 ( cpu_rz . m cpu k ) )
        = k + k 1
    }
    ( mem_w64 . m mem + + uc UC_REGS 248 sp0 )
    ( mem_w64 . m mem + + uc UC_REGS 256 . . m cpu pc )
    ( mem_w64 . m mem + + uc UC_REGS 264 . . m cpu nzcv )
    ( mem_w32 . m mem + uc UC_VECTORS 0x46508001 )
    ( mem_w32 . m mem + + uc UC_VECTORS 4 528 )
    = k 0
    ~ < k 64 {
        ( mem_w64 . m mem + + + uc UC_VECTORS 16 * k 8 ( vec_at [i] . . m cpu f k ) )
        = k + k 1
    }
    : i record + sp FRAME_RECORD
    // mov x8, #139 and svc #0, for a C library that brings no code of its own
    ( mem_w64 . m mem record | 0xd2801168 << 0xd4000001 32 )
    ( cpu_wz . m cpu 30 ? != & flags SA_RESTORER 0 ( vec_at [i] . . m signals restorer sig ) record )
    ( cpu_wz . m cpu 0 sig )
    ( cpu_wz . m cpu 1 sp )
    ( cpu_wz . m cpu 2 uc )
    = . . m cpu sp sp
    = . . m cpu pc handler
    = . . m cpu sigmask | . . m cpu sigmask | ( vec_at [i] . . m signals mask sig ) ? != & flags SA_NODEFER 0 0 ( sig_bit sig )
    ? != & flags SA_RESETHAND 0 { ( vec_set [i] . . m signals handler sig 0 ) } {}
    ^ T
}

@ mem_zero_ok inout Mem m i addr i n → b {
    ? ! ( mem_ok m addr n ) { ^ F } {}
    ^ ( mem_zero m addr n )
}

@ signal_return inout Machine m → v {
    : i sp . . m cpu sp
    : i uc + sp FRAME_UC
    ? ! ( mem_ok . m mem sp FRAME_SIZE ) { ( signal_kill m SIGSEGV ) ^ v } {}
    : ~ i k 0
    ~ < k 31 {
        ( cpu_wz . m cpu k ( mem_r64 . m mem + + uc UC_REGS * k 8 ) )
        = k + k 1
    }
    = . . m cpu sp ( mem_r64 . m mem + + uc UC_REGS 248 )
    = . . m cpu pc ( mem_r64 . m mem + + uc UC_REGS 256 )
    = . . m cpu nzcv & ( mem_r64 . m mem + + uc UC_REGS 264 ) 0xF0000000
    = . . m cpu sigmask ( mem_r64 . m mem + uc UC_MASK )
    = k 0
    ~ < k 64 {
        ( vec_set [i] . . m cpu f k ( mem_r64 . m mem + + + uc UC_VECTORS 16 * k 8 ) )
        = k + k 1
    }
    = . . m cpu watched -1
}

// the lowest signal that can be taken out of `waiting`, 0 for none
@ signal_first i waiting i mask → i {
    // 9 and 19 cannot be blocked
    : i open & waiting ~ & mask ~ 0x40100
    ? == open 0 { ^ 0 } {}
    : ~ i k 1
    ~ == & open ( sig_bit k ) 0 { = k + k 1 }
    ^ k
}

// Let the signals that wait take effect. Cheap when there are none.
@ signals_deliver inout Machine m → v {
    ( signals_collect m )
    : ~ b more T
    ~ & more ( machine_running m ) {
        = more F
        : i shared . . m signals pending
        : ~ i sig ( signal_first | shared . . m cpu pending . . m cpu sigmask )
        ? & == sig 0 > ( vec_len [Cpu] . m parked ) 0 {
            // another thread may take it
            : ~ i who -1
            : ~ i k 0
            ~ < k ( vec_len [Cpu] . m parked ) {
                ?? ( vec_get [Cpu] . m parked k ) {
                    F → {}
                    T c → { ? & & == who -1 != . c tstate 2 != ( signal_first | shared . c pending . c sigmask ) 0 { = who k } {} }
                }
                = k + k 1
            }
            ? >= who 0 {
                ( machine_switch m who )
                = sig ( signal_first | shared . . m cpu pending . . m cpu sigmask )
            } {}
        } {}
        ? & != sig 0 != . . m cpu tstate 2 {
            = more T
            : i keep ~ ( sig_bit sig )
            = . . m signals pending & . . m signals pending keep
            = . . m cpu pending & . . m cpu pending keep
            : i handler ( vec_at [i] . . m signals handler sig )
            ? | == sig SIGKILL & == handler 0 ( sig_deadly sig ) { ( signal_kill m sig ) } {
                ? > handler 1 {
                    ( signal_wake m != & ( vec_at [i] . . m signals flags sig ) SA_RESTART 0 )
                    ? ! ( signal_enter m sig 0 0 ) { ( signal_kill m SIGSEGV ) } {}
                } {}
            }
        } {}
    }
}

// A fault of the instruction at pc: T when a handler takes it.
@ signal_fault inout Machine m i sig i pc i addr → b {
    ? . . m mem system { ^ F } {}
    ? <= ( vec_at [i] . . m signals handler sig ) 1 { ^ F } {}
    ? != & . . m cpu sigmask ( sig_bit sig ) 0 { ^ F } {}
    = . . m cpu pc pc
    ^ ( signal_enter m sig addr 1 )
}

// ── the system calls ────────────────────────────────────────────

@ sig_answer inout Machine m i r → v { ( cpu_wz . m cpu 0 r ) }

@ sys_rt_sigaction inout Machine m → v {
    : i sig ( arg_int m 0 )
    : i act ( cpu_rz . m cpu 1 )
    : i old ( cpu_rz . m cpu 2 )
    ? | | < sig 1 > sig 64 & != act 0 | == sig SIGKILL == sig SIGSTOP { ( sig_answer m -22 ) ^ v } {}
    ? | & != act 0 ! ( mem_ok . m mem act 32 ) & != old 0 ! ( mem_ok . m mem old 32 ) { ( sig_answer m -14 ) ^ v } {}
    : i h ( vec_at [i] . . m signals handler sig )
    : i f ( vec_at [i] . . m signals flags sig )
    : i r ( vec_at [i] . . m signals restorer sig )
    : i k ( vec_at [i] . . m signals mask sig )
    ? != act 0 {
        ( vec_set [i] . . m signals handler sig ( mem_r64 . m mem act ) )
        ? == sig SIGSEGV { = . m precise > ( vec_at [i] . . m signals handler sig ) 1 } {}
        ( vec_set [i] . . m signals flags sig ( mem_r64 . m mem + act 8 ) )
        ( vec_set [i] . . m signals restorer sig ( mem_r64 . m mem + act 16 ) )
        ( vec_set [i] . . m signals mask sig ( mem_r64 . m mem + act 24 ) )
    } {}
    ? != old 0 {
        ( mem_w64 . m mem old h )
        ( mem_w64 . m mem + old 8 f )
        ( mem_w64 . m mem + old 16 r )
        ( mem_w64 . m mem + old 24 k )
    } {}
    ( sig_answer m 0 )
}

@ sys_rt_sigprocmask inout Machine m → v {
    : i how ( arg_int m 0 )
    : i set ( cpu_rz . m cpu 1 )
    : i old ( cpu_rz . m cpu 2 )
    ? | & != set 0 ! ( mem_ok . m mem set 8 ) & != old 0 ! ( mem_ok . m mem old 8 ) { ( sig_answer m -14 ) ^ v } {}
    ? & != set 0 | < how 0 > how 2 { ( sig_answer m -22 ) ^ v } {}
    : i now . . m cpu sigmask
    ? != set 0 {
        : i x ( mem_r64 . m mem set )
        = . . m cpu sigmask ?? how { 0 → | now x 1 → & now ~ x _ → x }
    } {}
    ? != old 0 { ( mem_w64 . m mem old now ) } {}
    ( sig_answer m 0 )
}

@ sys_rt_sigpending inout Machine m → v {
    : i set ( cpu_rz . m cpu 0 )
    ? ! ( mem_ok . m mem set 8 ) { ( sig_answer m -14 ) ^ v } {}
    ( mem_w64 . m mem set & . . m cpu sigmask | . . m cpu pending . . m signals pending )
    ( sig_answer m 0 )
}

// wait under another mask until a handler has run
@ sys_rt_sigsuspend inout Machine m → v {
    : i set ( cpu_rz . m cpu 0 )
    ? ! ( mem_ok . m mem set 8 ) { ( sig_answer m -14 ) ^ v } {}
    = . . m cpu mask_kept . . m cpu sigmask
    = . . m cpu sigmask ( mem_r64 . m mem set )
    = . . m cpu tstate 1
    = . . m cpu pend_op 9
}

@ sys_sigaltstack inout Machine m → v {
    : i new ( cpu_rz . m cpu 0 )
    : i old ( cpu_rz . m cpu 1 )
    ? | & != new 0 ! ( mem_ok . m mem new 24 ) & != old 0 ! ( mem_ok . m mem old 24 ) { ( sig_answer m -14 ) ^ v } {}
    : i sp . . m cpu alt_sp
    : i size . . m cpu alt_size
    : b on & != size 0 & >= . . m cpu sp sp < . . m cpu sp + sp size
    ? != new 0 {
        ? on { ( sig_answer m -1 ) ^ v } {}
        : b off != & ( mem_r32 . m mem + new 8 ) 2 0
        : i want ( mem_r64 . m mem + new 16 )
        ? & ! off < want 5120 { ( sig_answer m -12 ) ^ v } {}
        = . . m cpu alt_sp ? off 0 ( mem_r64 . m mem new )
        = . . m cpu alt_size ? off 0 want
    } {}
    ? != old 0 {
        ( mem_w64 . m mem old sp )
        ( mem_w64 . m mem + old 8 ? == size 0 2 ? on 1 0 )
        ( mem_w64 . m mem + old 16 size )
    } {}
    ( sig_answer m 0 )
}

@ sys_kill inout Machine m → v {
    : i pid ( arg_int m 0 )
    : i sig ( arg_int m 1 )
    ? | < sig 0 > sig 64 { ( sig_answer m -22 ) ^ v } {}
    // the caller's group is taken to be the caller
    : i to ? | == pid 0 == pid -1 . m pid ? < pid 0 - 0 pid pid
    : b there ( signal_process m to sig )
    ( sig_answer m ? there 0 -3 )
}

inline @ vi_sx32 i x → i { ^ >> << x 32 32 }

// Argument k of a system call where the kernel takes an int: the low half of
// the register. What is above it is whatever the program left there.
@ arg_int Machine m i k → i { ^ ( vi_sx32 ( cpu_rz . m cpu k ) ) }

// The same where it takes an unsigned int that is a length or a count.
@ arg_uint Machine m i k → i { ^ & ( cpu_rz . m cpu k ) 0xFFFFFFFF }

@ sys_tkill inout Machine m i pid i tid i sig → v {
    ? | < sig 0 > sig 64 { ( sig_answer m -22 ) ^ v } {}
    ? & != pid -1 != pid . m pid {
        : b there ( signal_process m pid sig )
        ( sig_answer m ? there 0 -3 )
        ^ v
    } {}
    : b there ( signal_thread m tid sig )
    ( sig_answer m ? there 0 -3 )
}

@ timeval_ms inout Machine m i at → i { ^ + * ( mem_r64 . m mem at ) 1000 / + ( mem_r64 . m mem + at 8 ) 999 1000 }

@ timeval_put inout Machine m i at i ms → v {
    ( mem_w64 . m mem at / ms 1000 )
    ( mem_w64 . m mem + at 8 * % ms 1000 1000 )
}

// getitimer and setitimer, for the timer of real time
@ sys_itimer inout Machine m b set → v {
    : i new ? set ( cpu_rz . m cpu 1 ) 0
    : i old ( cpu_rz . m cpu ? set 2 1 )
    ? != ( arg_int m 0 ) 0 { ( sig_answer m -22 ) ^ v } {}
    ? | & != new 0 ! ( mem_ok . m mem new 32 ) & != old 0 ! ( mem_ok . m mem old 32 ) { ( sig_answer m -14 ) ^ v } {}
    : i now ( now_ms )
    : i at . . m signals alarm_at
    : i every . . m signals alarm_every
    ? != new 0 {
        : i first ( timeval_ms m + new 16 )
        = . . m signals alarm_every ( timeval_ms m new )
        = . . m signals alarm_at ? == first 0 0 + now first
    } {}
    ? != old 0 {
        ( timeval_put m old every )
        ( timeval_put m + old 16 ? == at 0 0 ? > at now - at now 1 )
    } {}
    ( sig_answer m 0 )
}
