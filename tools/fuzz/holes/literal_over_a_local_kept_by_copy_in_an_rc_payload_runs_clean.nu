// literal_over_a_local_kept_by_copy_in_an_rc_payload_runs_clean: a literal over a local - an option, a result, a struct, a variant - is handed to a function that puts a copy of it into an Rc's payload; the Rc outlives the local, and goes back to the caller, with calls that may panic in between.
// The function keeps a copy, with a String, a Vec or a share of its own. The engine took it to hold what the literal showed it, a handle of the caller's local, and refused the caller: "goes back holding a view of 'c'" (a regression of v0.106.0's work, github#3462; Lua's setmetatable met it).
// map: §2.10 | A2 | runs-clean | - | AGORA-1798: a copy of an argument holds the views of what a literal names, not a handle of it
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/rc.nu`

: N { ? ( Rc N ) up i n }

: Vm { ( Vec ( Rc N ) ) list i k }

: P { String name ( Vec i ) xs }

: | E { Has String None }

: M { ! String i res P pair E en ? Q q i n }

: Q { s text i k }

@ mk i n → ( Rc N ) { ^ ( rc_new [N] @ N { @ ?( Rc N ) { F } n } ) }

@ set_up ( Rc N ) t ? ( Rc N ) m → v {
    : ~ N x ( rc_take [N] t )
    = . x up m
    ( rc_restore [N] t x )
}

@ open inout Vm vm → v {
    : ( Rc N ) a ( mk 1 )
    : ( Rc N ) c ( mk 2 )
    ( set_up a @ ?( Rc N ) { T c } )
    ( vec_push [( Rc N )] . vm list a )
    : ( Rc N ) d ( mk 3 )
    ( vec_push [( Rc N )] . vm list d )
}

@ nums → ( Vec i ) {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 4 )
    ^ v
}

@ text → String { ^ ( string_from `a text long enough to be on the heap for sure` ) }

@ empty → M { ^ @ M { @ !String i { F 0 } @ P { ( string_new ) ( vec_new [i] ) } @ E { None } @ ?Q { F } 0 } }

@ set_all ( Rc M ) t ! String i r P p E e ? Q q → v {
    : ~ M x ( rc_take [M] t )
    = . x res r
    = . x pair p
    = . x en e
    = . x q q
    ( rc_restore [M] t x )
}

@ fill ( Rc M ) t s lit → v {
    : String c ( text )
    : String d ( text )
    : ( Vec i ) v ( nums )
    : String e ( text )
    : Q q @ Q { lit 1 }
    ( set_all t @ !String i { T c } @ P { d v } @ E { Has e } @ ?Q { T q } )
}

@ main → i {
    : ~ Vm vm @ Vm { ( vec_new [( Rc N )] ) 0 }
    ( open vm )
    : N first ( rc_get [N] ( vec_at [( Rc N )] . vm list 0 ) )
    ?? . first up {
        T u → { ( nurl_println_int . ( rc_get [N] u ) n ) }
        F → {}
    }
    : ( Rc M ) t ( rc_new [M] ( empty ) )
    ( fill t `a literal` )
    : M x ( rc_get [M] t )
    ?? . x res {
        T s → { ( nurl_println ( string_data s ) ) }
        F _ → {}
    }
    ( nurl_println ( string_data . . x pair name ) )
    ( nurl_println_int ( vec_at [i] . . x pair xs 0 ) )
    ?? . x en {
        Has s → { ( nurl_println ( string_data s ) ) }
        None → {}
    }
    ?? . x q {
        T k → { ( nurl_println . k text ) }
        F → {}
    }
    ^ 0
}
