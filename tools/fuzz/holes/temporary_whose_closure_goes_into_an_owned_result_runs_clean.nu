// temporary_whose_closure_goes_into_an_owned_result_runs_clean: a function makes a value with a destructor and no copy, and puts a copy of its argument's closure beside it; the argument is a temporary
// The result is its own: it holds what the closure captured and nothing of the temporary, which goes after the call
// map: §7.6 | A2 | runs-clean | - | AGORA-2263: what an argument held itself is no lend of the argument
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`

: ~ i g_gone 0

: H { i n }

% Drop H { @ drop H h → v { = g_gone + * g_gone 10 . h n } }

: Conf { String name ( @ i i ) dial }

: Conn { H h ( @ i i ) dial }

@ conf i by → Conf { ^ @ Conf { ( string_from `a name that is long enough` ) \ i x → i { ^ + x by } } }

@ made Conf c → Conn { ^ @ Conn { @ H { # i ( string_len . c name ) } . c dial } }

@ connect_to Conf c → !Conn i {
    ? == 0 ( string_len . c name ) { ^ @ !Conn i { F 1 } } {}
    : Conn m ( made c )
    ^ @ !Conn i { T m }
}

@ main → i {
    : i r ?? ( connect_to ( conf 7 ) ) {
        T c → { : ( @ i i ) d . c dial + * 10 ( d 1 ) g_gone }
        F e → e
    }
    ? && == r 80 == g_gone 26 {} {
        ( nurl_eprint `probe check failed: ` )
        ( nurl_eprintln ( nurl_str_int + * 1000 r g_gone ) )
        ^ 1
    }
    ^ 0
}
