// trait_object_in_a_trait_object_refused: the second type that an object may box finds the inner object done
// map: §2.11 | A2 | rejected | - | AGORA-2270: the second type that an object may box finds the inner object done
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

: Wr { ( Rc ( Vec i ) ) r }

% Drop Wr { @ drop Wr d → v { ( rc_set [( Vec i )] . d r ( vec_new [i] ) ) } }

% Hn [T] { @ hn T h → v }

: Rd { ( Slice i ) vw }

% Drop Rd { @ drop Rd d → v { ( nurl_println_int ( first . d vw ) ) } }

: Lf { i n }

% Hn Lf { @ hn Lf h → v {} }

% Hn Wr { @ hn Wr h → v {} }

: T1 { % Hn in i n }

% Hn T1 { @ hn T1 h → v {} }

: T2 { % Hn in Rd rd }

% Hn T2 { @ hn T2 h → v {} }

@ main → i {
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] ( mk 7 ) )
    : ( Slice i ) w ( slice_from_vec [i] ( rc_get [( Vec i )] r ) )
    : %Hn z1 ( dyn Hn @ T1 { ( dyn Hn @ Lf { 1 } ) 1 } )
    : %Hn z2 ( dyn Hn @ T2 { ( dyn Hn @ Wr { ( rc_clone [( Vec i )] r ) } ) @ Rd { w } } )
    ^ 0
}
