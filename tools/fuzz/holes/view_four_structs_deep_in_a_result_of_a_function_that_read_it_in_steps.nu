// view_four_structs_deep_in_a_result_of_a_function_that_read_it_in_steps: a function hands on a view four structs deep in its result, in another field than it came from, and it is read after its value was given another
// A summary names a place three steps deep: what is further in is somewhere in that place, not where the argument held it.
// map: §2.13 | A2 | rejected | - | AGORA-2254: a function hands on a view four structs deep in its result, in another field than it came from, and it is read after its value was given another
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ load i k → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v k ) ( vec_push [i] v + k 1 ) ^ v }

: Pair { ( Slice i ) a ( Slice i ) b }

: Box1 { Pair in }

: Box2 { Box1 in ( Slice i ) c }

: Box3 { ( Slice i ) d Box2 in }

@ twice Pair p → Box2 { ^ @ Box2 { @ Box1 { @ Pair { . p a . p a } } . p b } }

@ wrap Box1 p → Box3 { ^ @ Box3 { . . p in b ( twice . p in ) } }

@ main → i {
    : ( Vec i ) v ( load 10 )
    : ~ ( Vec i ) w ( load 20 )
    : Box1 a @ Box1 { @ Pair { ( slice_from_vec [i] w ) ( slice_from_vec [i] v ) } }
    : Box3 b ( wrap a )
    = w ( load 90 )
    ( nurl_println_int ( first . . . . b in in in b ) )
    ^ 0
}
