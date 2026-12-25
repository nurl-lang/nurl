// A name with no copy that `=` gave another binding's value, handed on: the
// binding whose value it holds gives it up, and every destructor runs once
// (AGORA-1844, AGORA-1857).
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `  drop ` ) ( nurl_println_int . h n ) } }

@ mk i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ us H h → i { ^ . h n }

@ eat sink H h → i { ^ ( us h ) }

: B { H f i k }

@ joined b c → B { : ~ H a ( mk 1 ) : ~ H o ( mk 2 ) : ~ H v ( mk 3 ) = v ? c a o ^ @ B { v 1 } }

@ again ? H a → ?? H { : ~ ? H v a = v a ^ @ ?? H { T v } }

@ regiven H a → i { : ~ H v a = v ( mk 5 ) : i r ( us a ) : ( Vec H ) y ( vec_new [H] ) ( vec_push [H] y v ) ^ r }

@ params b c H a H o → i { : ~ H v ( mk 6 ) = v ? c a o : H z v ^ ( eat z ) }

@ read B w → i { ^ ( us . w f ) }

@ lit H a → i { ^ ( read @ B { a 1 } ) }

@ closed b c → i { : ~ H o ( mk 1 ) : ~ H a o : H z ? c a ( mk 2 ) : ( @ i ) g \ → i { ^ ( eat z ) } ^ ( g ) }

@ say s what i n → v { ( nurl_print what ) ( nurl_print ` ` ) ( nurl_println_int n ) }

@ each b c → v {
    { : B b ( joined c ) ( say `joined` ( us . b f ) ) }
    ( say `params` ( params c ( mk 7 ) ( mk 8 ) ) )
    ( say `closed` ( closed c ) )
}

@ main → i {
    ( each T )
    ( each F )
    { : ?? H z ( again @ ?H { T ( mk 4 ) } ) ( say `again` ?? z { T q → ?? q { T h → ( us h ) F → 0 } F → 0 } ) }
    ( say `regiven` ( regiven ( mk 9 ) ) )
    ( say `lit` ( lit ( mk 10 ) ) )
    ^ 0
}
