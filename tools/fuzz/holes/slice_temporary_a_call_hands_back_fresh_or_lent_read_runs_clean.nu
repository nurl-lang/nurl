// slice_temporary_a_call_hands_back_fresh_or_lent_read_runs_clean: `( ln ( pick a fresh ) )`: released on the runs pick made a new one
// Closed (agora #891): a slice a call made, handed straight to another call, is a temporary of the caller's: released after the call by the inner call's answer (always fresh, or per run), as a binding of it is, unless the callee keeps it, sinks it, or hands it back whole; handed back, the result owns it by that bit (mem_arg_temps, mem_own_lendback).
// main 2a7b1153: LeakSanitizer reported the temporary slice never released.
// map: §7.6 | A2 | runs-clean | - | AGORA-891: `( ln ( pick a fresh ) )`: released on the runs pick made a new one
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ pick [i a b fresh → [i { ? fresh { ^ [i | 7 8 9] } {} ^ a }
@ ln [i a → i { ^ . a length }
@ run b fresh → v { : [i a [i | 1 2] ( nurl_println_int ( ln ( pick a fresh ) ) ) }
@ main → i { ( run T ) ( run F ) ^ 0 }
