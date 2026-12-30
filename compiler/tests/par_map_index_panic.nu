// A panic of the closure par_map_index runs (stdlib/std/par.nu) is the
// caller's, whichever thread it was raised on and however many there are: its
// `recover` gets it, once every lane is done. What the other lanes made is
// released (the leak gate runs this), and the next call works.
//
// requires: live
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/panic.nu`
$ `stdlib/std/par.nu`

@ words i nt i bad → v {
    : ( Arc ( Vec i ) ) data ( arc_new [( Vec i )] ( vec_iota 0 40 ) )
    : !v PanicInfo r ( recover \ → v {
        : ( Vec String ) out ( par_map_index [String] 40 nt \ i k → String {
            : String own ( string_from `item ` )
            ( string_push_int own ( vec_at [i] ( arc_get [( Vec i )] data ) k ) )
            ? == k bad { ( panic ( string_data own ) ) } {}
            ^ own
        } )
        ( nurl_print_int ( vec_len [String] out ) )
        ( nurl_print ` done, the last is ` )
        ( nurl_println ( string_data ( vec_at [String] out 39 ) ) )
    } )
    ?? r {
        T _ → {}
        F p → { ( nurl_print `caught: ` ) ( nurl_println ( string_data . p msg ) ) }
    }
}

@ main → i {
    ( nurl_println ? ( recover_active ) `a recover` `no recover` )
    : !v PanicInfo r ( recover \ → v { ( nurl_println ? ( recover_active ) `a recover` `no recover` ) } )
    ?? r { T _ → {} F _ → {} }
    : ~ i nt 1
    ~ < nt 5 {
        ( words nt 17 )
        ( words nt 40 )
        = nt + nt 1
    }
    // Every item fails: one message, and no lane is waited for in vain.
    : !v PanicInfo all ( recover \ → v { : ( Vec i ) _o ( par_map_index [i] 100 8 \ i _k → i { ( panic `each` ) ^ 0 } ) } )
    ?? all { T _ → {} F p → { ( nurl_println ( string_data . p msg ) ) } }
    ^ 0
}
