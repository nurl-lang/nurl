// try_payload_owned_once.nu — the payload that `\` takes out has one owner:
// the call it is handed to, or the caller of that call, or the name it is
// bound to (AGORA-1439, AGORA-1660). What each function allocates is
// released when it is done, and a `% Drop` runs once.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

& `libc` @ nurl_alloc_count → i

& `libc` @ nurl_free_count → i

: Log { i n String t }

% Drop Log { @ drop Log l → v { ( nurl_print `drop ` ) ( nurl_println_int . l n ) } }

: Conf { String host ? String user }

@ conf i n → !Conf i {
    ? == n 0 { ^ @ !Conf i { F 1 } } {}
    ^ @ !Conf i { T @ Conf { ( string_from `a host name for the heap` ) @ ?String { T ( string_from `a user name for the heap` ) } } }
}

@ log i n → !Log i { ? == n 0 { ^ @ !Log i { F 1 } } {} ^ @ !Log i { T @ Log { n ( string_from `a line for the heap` ) } } }

@ size Conf c → i { ^ + ( string_len . c host ) ?? . c user { T u → ( string_len u ) F → 0 } }

@ keep sink Conf c → i { ^ ( string_len . c host ) }

@ number Log l → i { ^ . l n }

@ close sink Log l → i { ^ . l n }

@ lent i n → !i i { ^ @ !i i { T ( size \ ( conf n ) ) } }

@ given i n → !i i { : !Conf i c ( conf n ) ^ @ !i i { T ( keep \ c ) } }

@ named i n → !i i { : !Conf i c ( conf n ) : Conf d \ c ^ @ !i i { T ( size d ) } }

@ pushed i n → !i i {
    : ( Vec Conf ) v ( vec_new [Conf] )
    : !Conf i c ( conf n )
    ( vec_push [Conf] v \ c )
    ( vec_push [Conf] v \ ( conf n ) )
    ^ @ !i i { T ( vec_len [Conf] v ) }
}

@ dropped i n → !i i { \ ( conf n ) ^ @ !i i { T 3 } }

@ picked i n → !i i { : !Conf i c ( conf n ) ^ @ !i i { T ( size \ { ? > n 1 c ( conf n ) } ) } }

@ logged i n → !i i { ^ @ !i i { T ( number \ ( log n ) ) } }

@ closed i n → !i i { : !Log i l ( log n ) ^ @ !i i { T ( close \ l ) } }

@ show s what ! i i r → v {
    ( nurl_print what )
    ?? r { T n → { ( nurl_print ` ` ) ( nurl_println_int n ) } F e → { ( nurl_print ` error ` ) ( nurl_println_int e ) } }
}

unsafe @ balance s what ( @ !i i i ) f → v {
    ( show what ( f 1 ) )
    : i a0 ( nurl_alloc_count )
    : i f0 ( nurl_free_count )
    : ~ i k 0
    ~ < k 50 { ?? ( f % k 3 ) { T _ → {} F _ → {} } = k + k 1 }
    : i left - - ( nurl_alloc_count ) a0 - ( nurl_free_count ) f0
    ? != left 0 { ( nurl_print `  left: ` ) ( nurl_println_int left ) } {}
}

@ main → i {
    ( balance `lent` \ i n → !i i { ( lent n ) } )
    ( balance `given` \ i n → !i i { ( given n ) } )
    ( balance `named` \ i n → !i i { ( named n ) } )
    ( balance `pushed` \ i n → !i i { ( pushed n ) } )
    ( balance `dropped` \ i n → !i i { ( dropped n ) } )
    ( balance `picked` \ i n → !i i { ( picked n ) } )
    ( show `logged` ( logged 7 ) )
    ( show `closed` ( closed 8 ) )
    ( show `closed` ( closed 0 ) )
    ^ 0
}
