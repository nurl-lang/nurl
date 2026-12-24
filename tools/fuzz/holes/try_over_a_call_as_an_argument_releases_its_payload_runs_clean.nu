// try_over_a_call_as_an_argument_releases_its_payload: `( size \ ( conf h ) )`: the payload of a successful try is the call's argument, and nobody released it after the call. `\ ( mk )` as a statement, a block's or an arm's value the same.
// Closed: the payload is owned as that of the match `\` stands for, and an argument that owns is released after the call that borrows it (agora #1660, #1439).
// main (before this PR): LeakSanitizer.
// map: §2.2 | A2 | runs-clean | - | the payload of a try handed to a call is released after it
$ `stdlib/core/string.nu`

: Conf { String host ? String user i port }

@ text s h → !String i { ? == ( nurl_str_len h ) 0 { ^ @ !String i { F 1 } } {} ^ @ !String i { T ( string_from h ) } }

@ conf s h → !Conf i {
    ? == ( nurl_str_len h ) 0 { ^ @ !Conf i { F 2 } } {}
    ^ @ !Conf i { T @ Conf { ( string_from h ) @ ?String { T ( string_from h ) } 7 } }
}

@ size Conf c → i { ^ + ( string_len . c host ) . c port }

@ eat sink Conf c → i { ^ . c port }

@ res Conf c → !i i { ^ @ !i i { T ( string_len . c host ) } }

@ read s h → !i i { : i n ( string_len \ ( text h ) ) ^ @ !i i { T n } }

@ tail s h → !i i { ^ ( res \ ( conf h ) ) }

@ sunk s h → !i i { ^ @ !i i { T ( eat \ ( conf h ) ) } }

@ both s h → !i i {
    \ ( conf h )
    : Conf c { : i u 1 \ ( conf h ) }
    : Conf d ? > . c port 9 c \ ( conf h )
    ^ @ !i i { T + ( size \ ( conf h ) ) ( size d ) }
}

@ of ! i i r → i { ^ ?? r { T n → n F e → e } }

@ run s h → i { ^ + + ( of ( read h ) ) ( of ( tail h ) ) + ( of ( sunk h ) ) ( of ( both h ) ) }

@ main → i {
    : i sum + ( run `db.example.com` ) ( run `` )
    ? != sum 84 {
        ( nurl_eprintln ( nurl_str_cat `probe check failed: the sum is ` ( nurl_str_int sum ) ) )
        ^ 1
    } {}
    ^ 0
}
