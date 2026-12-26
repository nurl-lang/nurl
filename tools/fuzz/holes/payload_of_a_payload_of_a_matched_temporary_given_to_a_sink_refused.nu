// payload_of_a_payload_of_a_matched_temporary_given_to_a_sink_refused: `?? ( me 1 ) { V a → ?? a { T h → ( eat h ) F → 0 } … }`: by its own name, in one more match.
// Closed: a part of a payload that a match's temporary keeps is kept there too.
// Beside AGORA-1904. ASan: heap-use-after-free.
// map: §7.6 | A2 | rejected | - | the payload of a payload of a matched temporary enum, with no copy, given to a sink: released twice
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_println_int . h n ) } }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ mo i n → ?H { ^ @ ?H { T ( mk n ) } }

: | E { V ? H W i }

@ me i n → E { ^ @ E { V ( mo n ) } }

@ eat sink H x → i { ^ ( string_len . x t ) }

@ main → i {
    : ~ i r 0
    ?? ( me 1 ) { V a → { = r ?? a { T h → ( eat h ) F → 0 } } W n → { = r n } }
    ^ - r 31
}
