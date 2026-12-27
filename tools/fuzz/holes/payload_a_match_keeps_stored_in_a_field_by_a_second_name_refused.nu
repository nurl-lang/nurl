// payload_a_match_keeps_stored_in_a_field_by_a_second_name_refused: `?? ( mken 1 ) { VoH a → { : ?H w a  = . y f w } … }`: the match keeps the enum, and its payload, in a temporary.
// Closed: the temporary and `y` both released it. `= . y f a` was refused.
// AGORA-1918. ASan: heap-use-after-free.
// map: §7.6 | A2 | rejected | - | a payload with no copy that a match keeps, stored in a field by a second name
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_println_int . h n ) } }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ us H x → i { ^ + . x n ( string_len . x t ) }

@ eat sink H x → i { ^ . x n }

@ mko i n → ?H { ^ @ ?H { T ( mk n ) } }

@ uso ? H x → i { ^ ?? x { T q → ( us q ) F → -1 } }

@ eato sink ? H x → i { ^ ?? x { T q → . q n F → -1 } }

: | En { VoH ? H WoH i }

: B { ? H f i n }

@ mken i n → En { ^ @ En { VoH ( mko n ) } }

@ main → i {
    ?? ( mken 1 ) {
        VoH a → {
            : ?H w a
            : ~ B y @ B { ( mko 7 ) 1 }
            = . y f w
            ( nurl_println_int ( uso . y f ) )
        }
        WoH a → { ( nurl_println_int a ) }
    }
    ^ 0
}
