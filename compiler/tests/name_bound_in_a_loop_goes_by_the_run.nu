// name_bound_in_a_loop_goes_by_the_run.nu — `: String e m` in a loop, `m` a
// `: ~` binding from outside it that a later `=` in the body gives a value of its
// own, or a borrow: on the next run `e` takes over what `m` owns then, and only
// borrows what `m` borrows. (AGORA-1697)

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ ms i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

@ ln String x → i { ^ ( string_len x ) }

@ eat sink String a → v { ( nurl_print_int ( ln a ) ) ( nurl_print ` ` ) }

@ borrow_then_own b c → v {
    : ( Vec String ) xs ( vec_new [String] )
    ( vec_push [String] xs ( ms 7 ) )
    : ~ String m ( vec_at [String] xs 0 )
    : ~ i k 0
    ~ < k 3 { : String e m ? c { ( eat e ) } {} = m ( ms 9 ) = k + k 1 }
}

@ own_then_borrow b c → v {
    : ( Vec String ) xs ( vec_new [String] )
    ( vec_push [String] xs ( ms 7 ) )
    : ~ String m ( ms 1 )
    : ~ i k 0
    ~ < k 3 { : String e m ? c { ( eat e ) } {} = m ( vec_at [String] xs 0 ) = k + k 1 }
}

@ through_a_cursor → i {
    : ( Vec String ) xs ( vec_new [String] )
    ( vec_push [String] xs ( ms 7 ) )
    : ( Vec String ) ys ( vec_new [String] )
    : ~ String m ( vec_at [String] xs 0 )
    : ~ i k 0
    ~ < k 3 { : ~ String e m ( vec_push [String] ys e ) = m ( ms 9 ) = k + k 1 }
    ^ ( vec_len [String] ys )
}

@ in_two_loops → v {
    : ( Vec String ) xs ( vec_new [String] )
    ( vec_push [String] xs ( ms 7 ) )
    : ~ String m ( ms 1 )
    : ~ i k 0
    ~ < k 2 {
        : ~ i j 0
        ~ < j 2 { : String e m ( eat e ) = m ( vec_at [String] xs 0 ) = j + j 1 }
        = m ( ms 9 )
        = k + k 1
    }
    ( eat m )
}

@ main → i {
    ( borrow_then_own T ) ( borrow_then_own F )
    ( own_then_borrow T ) ( own_then_borrow F )
    ( nurl_print_int ( through_a_cursor ) ) ( nurl_print ` ` )
    ( in_two_loops )
    ( nurl_println `` )
    ^ 0
}
