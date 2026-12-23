// view_of_a_replaced_holder_kept_in_the_value_that_replaces_it: each round of a loop builds a struct that views its own String and keeps, in another field, the view the struct it is about to replace had of its own; the replaced one is released, and the kept view is read.
// The two views are loans of one place, made for the same reason in two rounds: the new one is live and the kept one, on its way into the binding in the same value, ended with the old String.
// map: §2.10 | A1 | rejected | - | AGORA-1568: an ended view of the target's old value, in the value the target is given, beside the live view of the new one
$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`

: H { String text ( Slice u ) own ( Slice u ) other }

@ main → i {
    : String t0 ( string_from `a text long enough to be on the heap, surely` )
    : ( Slice u ) v0 ( string_bytes t0 )
    : ~ H cur @ H { t0 v0 ( slice_empty [u] ) }
    : ~ i k 0
    ~ < k 4 {
        : ( Slice u ) old . cur own
        : String t ( string_from `another text long enough to be on the heap` )
        : ( Slice u ) v ( string_bytes t )
        : H next @ H { t v old }
        = cur next
        ( nurl_println ( nurl_str_int # i ( slice_at [u] . cur other 2 ) ) )
        = k + k 1
    }
    ^ 0
}
