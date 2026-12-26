// payload_of_a_matched_temporary_given_to_a_sink_by_a_second_name_refused: `?? ( mk 1 ) { V a → { : ?H vv a  ( eat vv ) } … }`. The match keeps the enum in a temporary, which releases the payload after the `??`. `( eat a )` was refused.
// Closed: a second name of such a payload, or of a part of it, is given to no callee and no literal that takes it.
// AGORA-1904. ASan: heap-use-after-free.
// map: §7.6 | A2 | rejected | - | the payload of a matched temporary enum, with no copy, given to a sink by a second name: released twice
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_println_int . h n ) } }

: | E { V ? H W i }

@ mk i n → E { ^ @ E { V @ ?H { T @ H { n ( string_from `a text long enough for the heap` ) } } } }

@ eat sink ? H x → i { ^ ?? x { T h → ( string_len . h t ) F → 0 } }

@ main → i {
    : ~ i r 0
    ?? ( mk 1 ) { V a → { : ?H vv a = r ( eat vv ) } W n → { = r n } }
    ^ - r 31
}
