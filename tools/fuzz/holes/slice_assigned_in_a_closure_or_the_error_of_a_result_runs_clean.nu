// slice_assigned_in_a_closure_or_the_error_of_a_result_runs_clean: an owned slice given a new value by a closure that captured it, and one that is the error of a result
// main ec5b67431: both leaked.
// map: §7.6 | A2 | runs-clean | - | AGORA-1512: a captured slice assigned, a slice as the error of a result
@ mk b c → !i [i { ? c { ^ @ !i [i { T 1 } } {} ^ @ !i [i { F [i | 1 2 3] } }
@ f b c → i { ?? ( mk c ) { T v → { ^ v } F e → { ^ . e length } } }
@ main → i {
    : ~ [i zz [i | 1]
    : r \ → v { = zz [i | 2] }
    ( r )
    : i k 0
    ( nurl_println_int . zz k )
    ( nurl_println_int + ( f T ) ( f F ) )
    ^ 0
}
