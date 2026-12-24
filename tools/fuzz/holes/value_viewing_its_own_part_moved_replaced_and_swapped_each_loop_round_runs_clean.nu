// value_viewing_its_own_part_moved_replaced_and_swapped_each_loop_round_runs_clean: a struct that views its own String is moved into a binding, swapped with another, wrapped in one of its own type, pushed into a Vec out of an option, and read, in every round of a loop: its view goes with it and is live where it went.
// main b95ef7793: the compiler never ended on `swap` and `wrap`, and refused `replace` and `collect` though it accepts what one round of each does.
// map: §2.10 | A1 | runs-clean | - | AGORA-1568: what a value views of its own parts, across moves in a loop
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: H { String text ( Slice u ) own ( Vec H ) kids }

@ mk i k → H {
    : String t ( string_from ( nurl_str_cat `a text long enough to be on the heap, surely ` ( nurl_str_int k ) ) )
    : ( Slice u ) v ( string_bytes t )
    ^ @ H { t v ( vec_new [H] ) }
}

@ look ( Slice u ) v → v { ( nurl_println ( nurl_str_int # i ( slice_at [u] v - ( slice_len [u] v ) 1 ) ) ) }

@ replace → v {
    : ~ H a ( mk 0 )
    : ~ i k 1
    ~ < k 4 { ( look . a own ) : H next ( mk k ) = a next ( look . a own ) = k + k 1 }
}

@ swap → v {
    : ~ H a ( mk 1 )
    : ~ H b ( mk 2 )
    : ~ i k 0
    ~ < k 5 { : H t a = a b = b t ( look . a own ) ( look . b own ) = k + k 1 }
}

@ wrap → v {
    : ~ H cur ( mk 0 )
    : ~ i k 1
    ~ < k 4 {
        : ( Vec H ) kids ( vec_new [H] )
        ( vec_push [H] kids cur )
        : String t ( string_from `a text long enough to be on the heap, again 5` )
        : ( Slice u ) v ( string_bytes t )
        = cur @ H { t v kids }
        ( look . cur own )
        = k + k 1
    }
    ~ e . cur kids { ( look . e own ) }
}

@ collect → v {
    : ( Vec H ) out ( vec_new [H] )
    : ~ i k 0
    ~ < k 4 {
        : ?H o @ ?H { T ( mk k ) }
        ?? o { T x → { ( vec_push [H] out x ) } F → {} }
        = k + k 1
    }
    ~ e out { ( look . e own ) }
}

@ main → i { ( replace ) ( swap ) ( wrap ) ( collect ) ^ 0 }
