// brackets — scan an embedded bracket string with a stack; print the
// maximum nesting depth if it is fully balanced, else 0.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ main → i {
    : s text `(([{}]))[]{}`
    : i n ( nurl_str_len text )
    : ( Vec i ) stack ( vec_new [i] )
    : ~ i depth 0
    : ~ i maxd 0
    : ~ i bad 0
    : ~ i i 0
    ~ < i n {
        : i c ( nurl_str_get text i )
        ? | == c 40 | == c 91 == c 123 {
            ( vec_push [i] stack c )
            = depth + depth 1
            ? > depth maxd { = maxd depth } {}
        } {
            ? | == c 41 | == c 93 == c 125 {
                : i want ? == c 41 40 - c 2
                ?? ( vec_pop [i] stack ) {
                    T open → {
                        ? != open want { = bad 1 } {}
                        = depth - depth 1
                    }
                    F → { = bad 1 }
                }
            } {}
        }
        = i + i 1
    }
    : ~ i result 0
    ? && == ( vec_len [i] stack ) 0 == bad 0 { = result maxd } {}
    ( nurl_println_int result )
    ^ 0
}
