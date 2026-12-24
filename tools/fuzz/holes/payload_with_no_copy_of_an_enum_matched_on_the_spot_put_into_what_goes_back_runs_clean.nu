// payload_with_no_copy_of_an_enum_matched_on_the_spot_put_into_what_goes_back_runs_clean: `?? ( mw ) { One a → { ^ @ E { a 1 } } … }`, a with a `% Drop`: the match's temporary kept the payload and ran its destructor before the caller read the literal. The same with `^ @ ?K { T a }` and with `= o a`, `o` an `inout` parameter.
// The literal and the store take the payload out of the temporary, as `^ a` does; read on the way, and in one of two returns, too.
// map: §2.4, §7.6 | A2 | runs-clean | - | AGORA-1806
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: K { i n String t }

: E { K k i z }

: | W { Non One K }

% Drop K { @ drop K h → v { ( nurl_print `d` ) ( nurl_println_int . h n ) } }

@ mk i n → K { ^ @ K { n ( string_from `a text long enough for the heap` ) } }

@ mw i n → W { ^ @ W { One ( mk n ) } }

@ lit → E {
    ?? ( mw 1 ) { One a → { ^ @ E { a 1 } } _ → {} }
    ^ @ E { ( mk 9 ) 0 }
}

@ opt → ?K {
    ?? ( mw 2 ) { One a → { ^ @ ?K { T a } } _ → {} }
    ^ @ ?K { F }
}

@ sto inout K o → v { ?? ( mw 3 ) { One a → { = o a } _ → {} } }

@ either i n → E {
    ?? ( mw n ) {
        One a → {
            ? == . a n 4 { ^ @ E { ( mk 8 ) 0 } } {}
            ^ @ E { a ( string_len . a t ) }
        }
        _ → {}
    }
    ^ @ E { ( mk 9 ) 0 }
}

@ main → i {
    : E e ( lit )
    ( nurl_println ( string_data . . e k t ) )
    ?? ( opt ) { T x → { ( nurl_println_int . x n ) } F → {} }
    : ~ K z ( mk 5 )
    ( sto z )
    ( nurl_println_int . z n )
    : E f ( either 4 )
    : E g ( either 6 )
    ( nurl_println_int + + . . f k n * 10 . . g k n * 100 . g z )
    ^ 0
}
