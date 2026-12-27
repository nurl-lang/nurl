// closure_field_replaced_or_read_into_a_literal_runs_clean: a closure in a struct in a struct given another value, `= . . w b f ( mk )`, also through an inout place and in the body of a closure that captured the struct; and a closure read out of a field or a block into a literal a call is given on the spot, `( use @ W { . w f 1 } )`.
// Guard for AGORA-1895: the replaced closure, or the one the literal took, leaked.
// map: §7.4 | A2 | runs-clean | - | a closure field at any depth releases the closure it had when it is given another; a closure read into an argument's literal is the literal's own
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/panic.nu`

: B { String k i z }

@ mk i n → String { ^ ( string_from `a text long enough for the heap` ) }

: W { ( @ i ) f i n } : BB { W b i k } : BO { BB o i m } : WS { ( @ i ) f String s } : BS { WS b i k }

@ mc i n → ( @ i ) { : String t ( mk n ) ^ \ → i { ^ + n ( string_len t ) } }

@ mw i n → W { ^ @ W { ( mc n ) 1 } }

@ mbb i n → BB { ^ @ BB { ( mw n ) 1 } }

@ us W w → i { : ( @ i ) g . w f ^ ( g ) }

@ ub BB b → i { ^ ( us . b b ) }

@ uv ( Vec W ) v → i { ^ ( us ( vec_at [W] v 0 ) ) }

@ use_s W w → i { ^ + 1 ( us w ) }

@ sk sink W w → i { ^ ( us w ) }

: WD { ( @ i ) f i n }

% Drop WD { @ drop WD h → v { ( nurl_print `d` ) ( nurl_println_int . h n ) } }

: BD { WD b i k } : SL { [String xs i n } : BL { SL b i k } : | EW { Ea W Eb } @ uo ? W o → i { ^ ?? o { T w → ( us w ) F → 0 } } @ ue EW e → i { ^ ?? e { Ea w → ( us w ) Eb → 0 } } @ ud WD w → i { : ( @ i ) g . w f ^ ( g ) }
@ g_2a b c → i { : ~ BB w @ BB { @ W { ( mc 1 ) 1 } 1 } = . . w b f ( mc 3 ) ^ ( ub w ) }

@ g_2b b c → i { : ~ BB w @ BB { @ W { ( mc 1 ) 1 } 1 } = . . w b f \ → i { ^ 7 } ^ ( ub w ) }

@ g_2d b c → i { : ~ BO w @ BO { ( mbb 1 ) 1 } = . . . w o b f ( mc 3 ) ^ ( ub . w o ) }

@ g_2e b c → i { : ~ BB w @ BB { @ W { ( mc 1 ) 1 } 1 } ? c { = . . w b f ( mc 3 ) } {} ^ ( ub w ) }

@ g_2f b c → i { : ~ BB w @ BB { @ W { ( mc 1 ) 1 } 1 } = . w b ( mw 3 ) ^ ( ub w ) }

@ g_2h b c → i { : ~ W w @ W { ( mc 1 ) 1 } ^ ( us @ W { . w f 1 } ) }

@ g_2i b c → i { : ~ W w @ W { ( mc 1 ) 1 } : ( @ i ) h ( mc 2 ) ^ ( us @ W { { h } 1 } ) }

@ g_2j b c → i { : ~ W w @ W { ( mc 1 ) 1 } ^ ( us @ W { { ( mc 3 ) } 1 } ) }

@ g_2k b c → i { : ~ W w @ W { ( mc 1 ) 1 } ^ + ( us w ) ( us @ W { { . w f } 1 } ) }

@ g_2l b c → i { : ~ W w @ W { ( mc 1 ) 1 } ^ ( us @ W { ? c . w f ( mc 4 ) 1 } ) }

@ g_2m b c → i { : ~ W w @ W { ( mc 1 ) 1 } : ( @ i ) h ( mc 2 ) ^ ( us @ W { ? c h ( mc 4 ) 1 } ) }

@ g_2n b c → i { : ~ W w @ W { ( mc 1 ) 1 } : ( @ i ) h ( mc 2 ) ^ ( us @ W { h 1 } ) }

@ g_2o b c → i { : ~ W w @ W { ( mc 1 ) 1 } ^ ( ub @ BB { @ W { . w f 1 } 2 } ) }

@ g_2p b c → i { : ~ W w @ W { ( mc 1 ) 1 } ^ ( sk @ W { . w f 1 } ) }

@ g_2q b c → i { : ~ W w @ W { ( mc 1 ) 1 } ^ ( us @ W { . ( mw 5 ) f 1 } ) }

@ g_2r b c → i { : [( @ i ) a [( @ i ) | { . ( mw 5 ) f }] : ( @ i ) h . a 0 ^ ( h ) }

@ g_2s b c → i { : [( @ i ) a [( @ i ) | . ( mw 5 ) f] : ( @ i ) h . a 0 ^ ( h ) }

@ g_2t b c → i { : ~ W w @ W { ( mc 1 ) 1 } : [( @ i ) a [( @ i ) | { . w f } ( mc 2 )] : ( @ i ) h . a 0 ^ ( h ) }

@ g_2u b c → i { : ~ W w @ W { ( mc 1 ) 1 } : W y @ W { . w f 1 } ^ ( us y ) }

@ g_2v b c → i { : W y @ W { { . ( mw 5 ) f } 1 } ^ ( us y ) }

@ g_2w b c → i { ^ ( us @ W { { . ( mw 5 ) f } 1 } ) }

@ g_2x b c → i { : ~ BS w @ BS { @ WS { ( mc 1 ) ( mk 1 ) } 1 } = . . w b f ( mc 3 ) = . . w b s ( mk 2 ) : ( @ i ) h . . w b f ^ ( h ) }

@ hh_3a inout BB w → v { = . . w b f ( mc 3 ) } @ g_3a b c → i { : ~ BB w @ BB { @ W { ( mc 1 ) 1 } 1 } ( hh_3a w ) ^ ( ub w ) }

@ g_3b b c → i { : ~ BB w @ BB { @ W { ( mc 1 ) 1 } 1 } : ~ BB y w = . . y b f ( mc 3 ) ^ + ( ub y ) ( ub w ) }

@ g_3d b c → i { : ~ BB w @ BB { @ W { ( mc 1 ) 1 } 1 } : ~ i k 0 ~ < k 3 { = . . w b f ( mc k ) = k + k 1 } ^ ( ub w ) }

@ g_3e b c → i { : ~ BD w @ BD { @ WD { ( mc 1 ) 1 } 1 } = . . w b f ( mc 3 ) ^ ( ud . w b ) }

@ g_3f b c → i { : ~ BL w @ BL { @ SL { [String | ( mk 1 )] 1 } 1 } = . . w b xs [String | ( mk 2 )] ^ . w k }

@ g_3g b c → i { : ~ SL w @ SL { [String | ( mk 1 )] 1 } = . w xs [String | ( mk 2 )] ^ . w n }

@ g_3h b c → i { : ~ W w @ W { ( mc 1 ) 1 } ^ ( uo @ ?W { T @ W { . w f 1 } } ) }

@ g_3i b c → i { : ~ W w @ W { ( mc 1 ) 1 } ^ ( ue @ EW { Ea @ W { . w f 1 } } ) }

@ g_3j b c → i { : ~ BB w @ BB { @ W { ( mc 1 ) 1 } 1 } ^ ( us @ W { . . w b f 1 } ) }

@ g_3k b c → i { : ~ BB w @ BB { @ W { ( mc 1 ) 1 } 1 } : ( @ v ) k \ → v { = . . w b f ( mc 3 ) } ( k ) ^ ( ub w ) }

@ g_3l b c → i { : ( Vec BB ) v ( vec_new [BB] ) ( vec_push [BB] v ( mbb 1 ) ) : ~ BB y ( vec_at [BB] v 0 ) = . . y b f ( mc 4 ) ^ + ( ub y ) ( ub ( vec_at [BB] v 0 ) ) }

@ g_3m b c → i { : ~ W w @ W { ( mc 1 ) 1 } ^ ( ud @ WD { . w f 1 } ) }

@ g_3n b c → i { : ~ W w @ W { ( mc 1 ) 1 } ?? ( recover \ → v { ( pn_3n @ W { . w f 1 } ) } ) { T u → {} F e → {} } ^ 1 } @ pn_3n W w → v { ( nurl_panic `x` ) }

@ g_3o b c → i { : ~ BB w @ BB { @ W { ( mc 1 ) 1 } 1 } ?? ( recover \ → v { : ~ BB q @ BB { @ W { ( mc 1 ) 1 } 1 } = . . q b f ( pc_3o 3 ) } ) { T u → {} F e → {} } ^ ( ub w ) } @ pc_3o i n → ( @ i ) { ? > n 2 { ( nurl_panic `x` ) } {} ^ ( mc n ) }

@ g_3p b c → i { : ~ BB w @ BB { @ W { ( mc 1 ) 1 } 1 } = . . w b f . . w b f ^ ( ub w ) }

@ g_3q b c → i { : ~ BB w @ BB { @ W { ( mc 1 ) 1 } 1 } : ~ BB y ( mbb 5 ) = . . w b f . . y b f ^ + ( ub y ) ( ub w ) }

@ g_3r b c → i { : ~ W w @ W { ( mc 1 ) 1 } ^ ( ug_3r @ W { . w f 1 } . w f ) } @ ug_3r W w ( @ i ) h → i { ^ + ( us w ) ( h ) }

@ g_3s b c → i { : ~ W w @ W { ( mc 1 ) 1 } : W z ( id_3s @ W { . w f 1 } ) ^ ( us z ) } @ id_3s W w → W { ^ w }

@ g_3u b c → i { : ~ W w @ W { ( mc 1 ) 1 } : ( @ i ) z ( idf_3u @ W { . w f 1 } ) ^ ( z ) } @ idf_3u W w → ( @ i ) { ^ . w f }

@ g_3v b c → i { : ~ ? BB o @ ?BB { T ( mbb 1 ) } ?? o { T y → { : ~ BB z y = . . z b f ( mc 2 ) } F → {} } ^ ?? o { T y → ( ub y ) F → 0 } }

@ g_4a b c → i { : ~ W w @ W { ( mc 1 ) 1 } : ( @ v ) k \ → v { = . w f ( mc 3 ) } ( k ) ( k ) ^ ( us w ) }

@ g_4b b c → i { : ~ BS w @ BS { @ WS { ( mc 1 ) ( mk 1 ) } 1 } : ( @ v ) k \ → v { = . . w b s ( mk 2 ) } ( k ) ( k ) ^ . w k }

@ g_4c b c → i { : ~ BB w @ BB { @ W { ( mc 1 ) 1 } 1 } : ( @ v ) k \ → v { = . . w b f ( mc 3 ) } ( k ) ( k ) ^ ( ub w ) }

@ g_4d b c → i { : ~ BB w @ BB { @ W { ( mc 1 ) 1 } 1 } : i z ( hh_4d w 3 ) ^ + z ( ub w ) } @ hh_4d BB w i n → i { : ~ BB y w = . . y b f ( mc n ) ^ ( ub y ) }

@ g_4e b c → i { : ~ BB w @ BB { @ W { ( mc 1 ) 1 } 1 } ( rr_4e \ → v { = . . w b f ( mc 3 ) } ) ^ ( ub w ) } @ rr_4e ( @ v ) k → v { ( k ) ( k ) }

@ g_4g b c → i { : ~ W w @ W { ( mc 1 ) 1 } : ( @ v ) k \ → v { : ~ W y w = . y f ( mc 3 ) } ( k ) ( k ) ^ ( us w ) }

@ main → i {
    ( nurl_println_int + ( g_2a T ) ( g_2a F ) )
    ( nurl_println_int + ( g_2b T ) ( g_2b F ) )
    ( nurl_println_int + ( g_2d T ) ( g_2d F ) )
    ( nurl_println_int + ( g_2e T ) ( g_2e F ) )
    ( nurl_println_int + ( g_2f T ) ( g_2f F ) )
    ( nurl_println_int + ( g_2h T ) ( g_2h F ) )
    ( nurl_println_int + ( g_2i T ) ( g_2i F ) )
    ( nurl_println_int + ( g_2j T ) ( g_2j F ) )
    ( nurl_println_int + ( g_2k T ) ( g_2k F ) )
    ( nurl_println_int + ( g_2l T ) ( g_2l F ) )
    ( nurl_println_int + ( g_2m T ) ( g_2m F ) )
    ( nurl_println_int + ( g_2n T ) ( g_2n F ) )
    ( nurl_println_int + ( g_2o T ) ( g_2o F ) )
    ( nurl_println_int + ( g_2p T ) ( g_2p F ) )
    ( nurl_println_int + ( g_2q T ) ( g_2q F ) )
    ( nurl_println_int + ( g_2r T ) ( g_2r F ) )
    ( nurl_println_int + ( g_2s T ) ( g_2s F ) )
    ( nurl_println_int + ( g_2t T ) ( g_2t F ) )
    ( nurl_println_int + ( g_2u T ) ( g_2u F ) )
    ( nurl_println_int + ( g_2v T ) ( g_2v F ) )
    ( nurl_println_int + ( g_2w T ) ( g_2w F ) )
    ( nurl_println_int + ( g_2x T ) ( g_2x F ) )
    ( nurl_println_int + ( g_3a T ) ( g_3a F ) )
    ( nurl_println_int + ( g_3b T ) ( g_3b F ) )
    ( nurl_println_int + ( g_3d T ) ( g_3d F ) )
    ( nurl_println_int + ( g_3e T ) ( g_3e F ) )
    ( nurl_println_int + ( g_3f T ) ( g_3f F ) )
    ( nurl_println_int + ( g_3g T ) ( g_3g F ) )
    ( nurl_println_int + ( g_3h T ) ( g_3h F ) )
    ( nurl_println_int + ( g_3i T ) ( g_3i F ) )
    ( nurl_println_int + ( g_3j T ) ( g_3j F ) )
    ( nurl_println_int + ( g_3k T ) ( g_3k F ) )
    ( nurl_println_int + ( g_3l T ) ( g_3l F ) )
    ( nurl_println_int + ( g_3m T ) ( g_3m F ) )
    ( nurl_println_int + ( g_3n T ) ( g_3n F ) )
    ( nurl_println_int + ( g_3o T ) ( g_3o F ) )
    ( nurl_println_int + ( g_3p T ) ( g_3p F ) )
    ( nurl_println_int + ( g_3q T ) ( g_3q F ) )
    ( nurl_println_int + ( g_3r T ) ( g_3r F ) )
    ( nurl_println_int + ( g_3s T ) ( g_3s F ) )
    ( nurl_println_int + ( g_3u T ) ( g_3u F ) )
    ( nurl_println_int + ( g_3v T ) ( g_3v F ) )
    ( nurl_println_int + ( g_4a T ) ( g_4a F ) )
    ( nurl_println_int + ( g_4b T ) ( g_4b F ) )
    ( nurl_println_int + ( g_4c T ) ( g_4c F ) )
    ( nurl_println_int + ( g_4d T ) ( g_4d F ) )
    ( nurl_println_int + ( g_4e T ) ( g_4e F ) )
    ( nurl_println_int + ( g_4g T ) ( g_4g F ) )
    ^ 0
}
