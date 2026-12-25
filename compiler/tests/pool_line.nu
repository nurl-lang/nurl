// pool_line.nu — the line of fibers in front of a pool (stdlib/std/pool.nu)
// under a random history of joins, of fibers that give up and of fibers that are
// served, held against a plain list:
//   - the one served is the one who has waited longest;
//   - giving up after one was served, or twice, changes nothing;
//   - the line keeps no more places than twice those who wait and a few, also
//     while the first in line stays and all behind it give up.

$ `stdlib/core/vec.nu`
$ `stdlib/std/pool.nu`

@ line → PoolLine { ^ @ PoolLine { ( vec_new [i] ) ( vec_new [i] ) 0 0 0 } }

@ short PoolLine l → b { ^ && <= ( vec_len [i] . l places ) + 8 * 2 . l n == ( vec_len [i] . l places ) ( vec_len [i] . l tickets ) }

// Take the first `k` with `ticket` out of the list.
@ out_of ( Vec i ) list i ticket → v {
    : ~ i k 0
    ~ < k ( vec_len [i] list ) {
        ? == ( vec_at [i] list k ) ticket { : ?i _t ( vec_remove [i] list k ) ^ } {}
        = k + k 1
    }
}

@ history i steps → b {
    : ~ PoolLine l ( line )
    : ( Vec i ) waiting ( vec_new [i] )  // tickets, the oldest first
    : ( Vec i ) all ( vec_new [i] )
    : ~ u64 x 3
    : ~ b right T
    : ~ i step 0
    ~ < step steps {
        = x + * x 6364136223846793005 1442695040888963407
        : i r # i >> x 34
        : i what % r 10
        // (a stretch where most join, one where most leave)
        : i joins ? == 0 % / step 400 2 5 3
        ? < what joins {
            : i ticket ( __pool_line_join l + 1000 step )
            = right && right ! ( vec_any [i] all \ i t → b { ^ == t ticket } )
            ( vec_push [i] waiting ticket )
            ? < ( vec_len [i] all ) 3000 { ( vec_push [i] all ticket ) } {}
            // (each fiber by its ticket: the number is the test's own)
            ( vec_set [i] . l places - ( vec_len [i] . l places ) 1 + 1 ticket )
        } {
            ? < what 8 {
                ? > ( vec_len [i] all ) 0 {
                    // any ticket ever given: often one that waits no more
                    : i near % / r 10 ? < ( vec_len [i] all ) 40 ( vec_len [i] all ) 40
                    : i ticket ( vec_at [i] all - - ( vec_len [i] all ) 1 near )
                    ( __pool_line_leave l ticket )
                    ( out_of waiting ticket )
                } {}
            } {
                : i got ( __pool_line_next l )
                ? == 0 ( vec_len [i] waiting ) { = right && right == got 0 } {
                    = right && right == got + 1 ( vec_at [i] waiting 0 )
                    ( out_of waiting ( vec_at [i] waiting 0 ) )
                }
            }
        }
        = right && && right ( short l ) == . l n ( vec_len [i] waiting )
        = step + step 1
    }
    ^ right
}

@ main → i {
    ( nurl_print `the one who waited longest is served: ` ) ( nurl_println ? ( history 6000 ) `yes` `NO` )

    // One waits on, and all who come after it give up.
    : ~ PoolLine l ( line )
    : i first ( __pool_line_join l 7 )
    : ~ i most 0
    : ~ i k 0
    ~ < k 5000 {
        ( __pool_line_leave l ( __pool_line_join l 8 ) )
        ? > ( vec_len [i] . l places ) most { = most ( vec_len [i] . l places ) } {}
        = k + k 1
    }
    ( nurl_print `places kept for one who waits: ` ) ( nurl_println_int most )
    ( nurl_print `it is served: ` ) ( nurl_println ? == ( __pool_line_next l ) 7 `yes` `NO` )
    ( __pool_line_leave l first )
    ( nurl_print `then nobody waits: ` ) ( nurl_println ? && == . l n 0 == ( __pool_line_next l ) 0 `yes` `NO` )
    ^ 0
}
