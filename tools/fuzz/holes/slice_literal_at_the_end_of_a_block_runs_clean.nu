// slice_literal_at_the_end_of_a_block_runs_clean: AGORA-1979 — a block that ends in a slice's literal, `: [String z { [String | ( mk )] }`, bound, assigned, given to a call or put in a field: the value was taken for a lend, and nobody released it. Leak. A block that ends in a call or in a struct's literal was right.
// map: §7.6 | B | runs-clean | - | AGORA-1979: a block's value is judged by what it ends in, a slice's literal as a struct's
$ `stdlib/core/string.nu`

: W { [String xs i n }

@ text → String { ^ ( string_from `a string that is long enough` ) }

@ mk → [String { ^ [String | ( text )] }

@ len [String x → i { ^ . x length }

@ main → i {
    : [String a { [String | ( text ) ( text )] }
    : ~ [String b ( mk )
    = b { ( nurl_println `block` ) [String | ( text )] }
    : W w @ W { { [String | ( text )] } 1 }
    : ?[String o @ ?[String { T { { [String | ( text )] } } }
    : ( @ i ) f { : [String z { [String | ( text )] } \ → i { ^ . z length } }
    ( nurl_println_int + . a length + . b length . . w xs length )
    ( nurl_println_int + ( len { [String | ( text )] } ) + ( f ) ?? o { T x → . x length F → 0 } )
    ^ 0
}
