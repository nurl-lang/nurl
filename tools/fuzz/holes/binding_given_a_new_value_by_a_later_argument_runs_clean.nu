// `( eat x { = x ( st 5 ) 4 } )`, `eat` defined below: a later argument gives the binding a new value, and the
// call reads the binding when it runs: the new one.
// Closed: the binding had been given up with the argument, so the new value was the callee's and the binding's.
// AGORA-1902. ASan: use after free.
// map: §7.6 | A2 | runs-clean | - | a binding named as an argument owns its value until the call runs
$ `stdlib/core/string.nu`

@ st i n → String { ^ ( string_from ? == n 1 `a text long enough for the heap` `another text that is long enough` ) }

@ go → i { : ~ String x ( st 1 ) ^ ( eat x { = x ( st 5 ) 4 } ) }

@ main → i { ( nurl_println_int ( go ) ) ^ 0 }

@ eat String s i k → i { : i r + ( string_len s ) k ( done s ) ^ r }

@ done sink String s → v {}
