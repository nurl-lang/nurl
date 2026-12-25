// field_of_a_calls_result_given_to_a_function_declared_below_runs_clean: `( late . ( mkb ) f )`, late declared further down and taking its argument over: the option was taken out of the result, and a copy of it handed over, so it leaked. The same for every field of a struct with a `% Drop`; and a function above that keeps the field was given a copy of what had been taken out.
// The field goes over once, whether the callee takes, keeps, reads or hands it back.
// map: §7.6 | A2 | runs-clean | - | AGORA-1531
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: B { ? String f i k }

: D { String t ? String f i k }

: S { String t i k }

% Drop D { @ drop D x → v { ( nurl_println `d` ) } }

@ ms → String { ^ ( string_from `some text on the heap` ) }

@ mkb → B { ^ @ B { @ ?String { T ( ms ) } 1 } }

@ mkd → D { ^ @ D { ( ms ) @ ?String { T ( ms ) } 1 } }

@ mks → S { ^ @ S { ( ms ) 1 } }

@ kept String h → i { : ( Vec String ) v ( vec_new [String] ) ( vec_push [String] v h ) ^ ( vec_len [String] v ) }

@ lend D d → D { ^ d }

@ main → i {
    ( nurl_println_int ( late . ( mkb ) f ) )
    ( nurl_println_int ( late . ( mkd ) f ) )
    ( nurl_println_int ( taken . ( mkd ) t ) )
    ( nurl_println_int ( stored . ( mkd ) t ) )
    ( nurl_println_int ( stored . ( mks ) t ) )
    ( nurl_println_int ( kept . ( mks ) t ) )
    ( nurl_println_int ( kept . ( mkd ) t ) )
    ( nurl_println_int ( read . ( mkb ) f ) )
    ( nurl_println ( string_data ( back . ( mks ) t ) ) )
    : D d ( mkd )
    ( nurl_println_int ( taken . ( lend d ) t ) )
    ^ 0
}

@ late ? String h → i { ^ ( eat h ) }

@ eat sink ? String h → i { ^ ?? h { T s → ( string_len s ) F → 0 } }

@ taken sink String h → i { ^ ( string_len h ) }

@ stored String h → i { : S s @ S { h 1 } ^ ( string_len . s t ) }

@ read ? String h → i { ^ ?? h { T s → ( string_len s ) F → 0 } }

@ back String h → String { ^ h }
