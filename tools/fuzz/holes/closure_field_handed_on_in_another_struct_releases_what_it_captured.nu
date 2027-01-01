// closure_field_handed_on_in_another_struct_releases_what_it_captured: a function hands back a struct with the closure in its argument, whose capture a `% Drop` reads when that struct goes, after what the capture views was given another value
// The closure and what it holds are at the field of the result: its release is found there.
// map: §2.11 | A2 | rejected | - | AGORA-2254: a function hands back a struct with the closure in its argument, whose capture a `% Drop` reads when that struct goes, after what the capture views was given another value
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

: Shelf { ( Slice i ) front ( Slice i ) back i n }

: Room { i a Shelf shelf ( Slice i ) door }

: Hall { Shelf first i b }

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ load i k → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v k ) ( vec_push [i] v + k 1 ) ^ v }

@ view ( Rc ( Vec i ) ) r → ( Slice i ) { ^ ( slice_from_vec [i] ( rc_get [( Vec i )] r ) ) }

: Reader { ( Slice i ) vw }

% Drop Reader { @ drop Reader d → v { ( nurl_println_int ( first . d vw ) ) } }

: Desk { i k ( @ i ) ask }

: Seat { ( @ i ) ask i b }

@ reader sink Reader d → ( @ i ) { ^ \ → i { ^ ( first . d vw ) } }

@ sit Desk d → Seat { ^ @ Seat { . d ask 2 } }

@ main → i {
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] ( load 8 ) )
    : Seat s ( sit @ Desk { 1 ( reader @ Reader { ( view r ) } ) } )
    ( rc_set [( Vec i )] r ( load 5 ) )
    ( nurl_println_int . s b )
    ^ 0
}
