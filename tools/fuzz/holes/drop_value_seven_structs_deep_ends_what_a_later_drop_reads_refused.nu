// drop_value_seven_structs_deep_ends_what_a_later_drop_reads_refused: the drop of a value in the seventh struct in empties an Rc's Vec, and the drop of an older binding reads a view of it
// The release of a value followed its fields six steps in.
// map: §2.14 | A2 | rejected | - | AGORA-2254: the drop of a value in the seventh struct in empties an Rc's Vec, and the drop of an older binding reads a view of it
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

: Rd { ( Slice i ) vw }

% Drop Rd { @ drop Rd d → v { ( nurl_println_int ( first . d vw ) ) } }

: Wr { ( Rc ( Vec i ) ) r }

% Drop Wr { @ drop Wr d → v { ( rc_set [( Vec i )] . d r ( vec_new [i] ) ) } }

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ reader sink Rd x → ( @ i ) { ^ \ → i { ^ ( first . x vw ) } }

: N0 { Wr x }
: N1 { N0 y i z }
: N2 { N1 y i z }
: N3 { N2 y i z }
: N4 { N3 y i z }
: N5 { N4 y i z }
: N6 { N5 y i z }

@ main → i {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] v )
    : ( Rc ( Vec i ) ) q ( rc_clone [( Vec i )] r )
    : Rd x @ Rd { ( slice_from_vec [i] ( rc_get [( Vec i )] q ) ) }
    : N6 h @ N6 { @ N5 { @ N4 { @ N3 { @ N2 { @ N1 { @ N0 { @ Wr { r } } 1 } 1 } 1 } 1 } 1 } 1 }
    ^ . h z
}
