// drops_of_one_type_nine_structs_deep: two values of one type nine structs deep, and between them one whose `% Drop` ends what the second views
// Deeper than paths are followed, a value of a type already released is released again where something ended in between.
// map: §2.14 | A2 | rejected | - | AGORA-2270: two values of one type nine structs deep, and between them one whose `% Drop` ends what the second views
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

: Wr { ( Rc ( Vec i ) ) r }

% Drop Wr { @ drop Wr d → v { ( rc_set [( Vec i )] . d r ( vec_new [i] ) ) } }

@ writer sink Wr x → ( @ i ) { ^ \ → i { ^ ( rc_strong [( Vec i )] . x r ) } }

: Rd { ( Slice i ) vw }

% Drop Rd { @ drop Rd d → v { ( nurl_println_int ( first . d vw ) ) } }

@ reader sink Rd x → ( @ i ) { ^ \ → i { ^ ( first . x vw ) } }

: L8 { Rd a Wr b Rd d }
: L7 { L8 x }
: L6 { L7 x }
: L5 { L6 x }
: L4 { L5 x }
: L3 { L4 x }
: L2 { L3 x }
: L1 { L2 x }
: L0 { L1 x }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] v )
    : ( Vec i ) o ( vec_new [i] )
    ( vec_push [i] o 5 )
    : L0 c @ L0 { @ L1 { @ L2 { @ L3 { @ L4 { @ L5 { @ L6 { @ L7 { @ L8 { @ Rd { ( slice_from_vec [i] o ) } @ Wr { ( rc_clone [( Vec i )] r ) } @ Rd { ( slice_from_vec [i] ( rc_get [( Vec i )] r ) ) } } } } } } } } } }
    ^ 0
}
