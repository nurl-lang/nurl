// weak_of_a_view_refused: a Weak does not hold what the Rc holds
// map: §2.11 | A2 | rejected | - | AGORA-2270: a Weak does not hold what the Rc holds
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`

@ first ( Slice i ) v → i { ?? ( slice_get [i] v 0 ) { T x → { ^ x } F → { ^ -1 } } }

@ mk i n → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v n ) ^ v }

@ main → i {
    : ~ ( Vec i ) v ( mk 7 )
    : ( Vec i ) u ( mk 8 )
    : ( Rc ( Slice i ) ) c ( rc_new [( Slice i )] ( slice_from_vec [i] v ) ) : ( Weak ( Slice i ) ) k ( rc_downgrade [( Slice i )] c ) : ?( Rc ( Slice i ) ) d ( weak_upgrade [( Slice i )] k )
    = v ( mk 9 )
    : i y ?? d { T x → ( first ( rc_get [( Slice i )] x ) ) F → 0 }
    ( nurl_println_int y )
    ^ 0
}
