// closure_over_a_struct_that_a_call_made_of_another_kept_in_a_vec: a closure over a struct that a call made with the closure of another struct is kept in a Vec, and what its inner closure's capture views is given another value before the Vec goes
// The `% Drop` of the capture, two closures and a struct deep, reads the view when the Vec is released.
// map: §2.11 | A2 | rejected | - | AGORA-2254: a closure over a struct that a call made with the closure of another struct is kept in a Vec
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

: Reader { ( Slice i ) vw }

% Drop Reader { @ drop Reader d → v { ( nurl_println_int ( first . d vw ) ) } }

: Hold { ( @ i ) f i n }

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ reader sink Reader d → ( @ i ) { ^ \ → i { ^ ( first . d vw ) } }

@ again Hold h → Hold { ^ @ Hold { . h f 2 } }

@ ask_hold Hold h → i { : ( @ i ) g . h f ^ ( g ) }

@ of_hold Hold h → ( @ i ) { ^ \ → i { ^ ( ask_hold h ) } }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 8 )
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] v )
    : ( Vec ( @ i ) ) kept ( vec_new [( @ i )] )
    ( vec_push [( @ i )] kept ( of_hold ( again @ Hold { ( reader @ Reader { ( slice_from_vec [i] ( rc_get [( Vec i )] r ) ) } ) 1 } ) ) )
    ( rc_set [( Vec i )] r ( vec_new [i] ) )
    ^ 0
}
