// deque_ring_oracle.nu — a Deque against a plain list, operation by
// operation: pushes and pops at both ends drawn from a fixed sequence, so
// the ring wraps, fills and grows with its head at many places. After each
// operation the ends and the length are compared, and now and then every
// element, a clone and an emptied deque. The elements own memory: under the
// sanitizers a slot read twice or left behind shows.

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/deque.nu`

@ next i x → i { ^ & + * x 1103515245 12345 2147483647 }

@ text i k → String { ^ ( string_from ( nurl_str_int k ) ) }

@ same ? String got i want → b {
    ^ ?? got { T x → != 0 ( nurl_str_eq ( string_data x ) ( nurl_str_int want ) ) F → F }
}

@ absent ? String got → b { ^ ?? got { T _x → F F → T } }

// `d` against `list` from `from` on: the length, the element at each end,
// and none past them.
@ ends_same ( Deque String ) d ( Vec i ) list i from → b {
    : i n - ( vec_len [i] list ) from
    ? != ( deque_len [String] d ) n { ^ F } {}
    ? ! & ( absent ( deque_get [String] d -1 ) ) ( absent ( deque_get [String] d n ) ) { ^ F } {}
    ? == n 0 { ^ & ( absent ( deque_front [String] d ) ) ( absent ( deque_back [String] d ) ) } {}
    ^ & ( same ( deque_front [String] d ) ( vec_at [i] list from ) ) ( same ( deque_back [String] d ) ( vec_at [i] list + from - n 1 ) )
}

// …and every element between them.
@ all_same ( Deque String ) d ( Vec i ) list i from → b {
    ? ! ( ends_same d list from ) { ^ F } {}
    : i n - ( vec_len [i] list ) from
    : ~ i k 0
    ~ < k n {
        ? ! ( same ( deque_get [String] d k ) ( vec_at [i] list + from k ) ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

@ main → i {
    : ~ i bad 0
    : ~ i x 7
    : ~ i round 0
    ~ < round 40 {
        : ( Deque String ) d ( deque_new [String] )
        // The list: its live part starts at `from`, with room before it for
        // what is pushed at the front.
        : ( Vec i ) list ( vec_new [i] )
        : ~ i k 0
        ~ < k 200 { ( vec_push [i] list 0 ) = k + k 1 }
        : ~ i from 200
        : ~ i step 0
        ~ < step 400 {
            = x ( next x )
            : i op % >> x 8 16
            : i n - ( vec_len [i] list ) from
            // early rounds pop more than they push: rings that stay small
            : i grow ? < round 20 7 10
            ? < op grow {
                ? & == % op 3 0 > from 0 {
                    = from - from 1
                    ( vec_set [i] list from step )
                    ( deque_push_front [String] d ( text step ) )
                } {
                    ( vec_push [i] list step )
                    ( deque_push_back [String] d ( text step ) )
                }
            } { ? == % op 2 0 {
                    : ?String got ( deque_pop_front [String] d )
                    ? == n 0 { ?? got { T _y → { = bad + bad 1 } F → {} } } {
                        ? ! ( same got ( vec_at [i] list from ) ) { = bad + bad 1 } {}
                        = from + from 1
                    }
                } {
                    : ?String got ( deque_pop_back [String] d )
                    ? == n 0 { ?? got { T _y → { = bad + bad 1 } F → {} } } {
                        ? ! ( same got ( vec_at [i] list + from - n 1 ) ) { = bad + bad 1 } {}
                        : ?i _p ( vec_pop [i] list )
                    }
                } }
            ? ! ( ends_same d list from ) { = bad + bad 1 } {}
            ? == % step 23 0 {
                ? ! ( all_same d list from ) { = bad + bad 1 } {}
                : ( Deque String ) copy ( Deque_clone [String] d )
                ? ! ( all_same copy list from ) { = bad + bad 1 } {}
                ( deque_push_back [String] copy ( text -1 ) )
                ? ! ( all_same d list from ) { = bad + bad 1 } {}
                ( deque_clear [String] copy )
                ( deque_push_front [String] copy ( text 5 ) )
                ? | != ( deque_len [String] copy ) 1 ! ( same ( deque_back [String] copy ) 5 ) { = bad + bad 1 } {}
            } {}
            = step + step 1
        }
        ? ! ( all_same d list from ) { = bad + bad 1 } {}
        = round + round 1
    }
    ( nurl_print `differences: ` ) ( nurl_println_int bad )
    ^ ? == bad 0 0 1
}
