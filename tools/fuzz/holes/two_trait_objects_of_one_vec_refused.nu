// two_trait_objects_of_one_vec_refused: the destructor of one boxed value ends what that of the next reads
// map: §2.11 | A2 | rejected | - | AGORA-2270: the destructor of one boxed value ends what that of the next reads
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

% Hn Wr { @ hn Wr h → v {} }

% Hn Rd { @ hn Rd h → v {} }

@ main → i {
    : ( Rc ( Vec i ) ) r ( rc_new [( Vec i )] ( mk 7 ) )
    : ( Vec % Hn ) hs ( vec_new [% Hn] )
    ( vec_push [% Hn] hs ( dyn Hn @ Wr { ( rc_clone [( Vec i )] r ) } ) )
    ( vec_push [% Hn] hs ( dyn Hn @ Rd { ( slice_from_vec [i] ( rc_get [( Vec i )] r ) ) } ) )
    ^ 0
}
