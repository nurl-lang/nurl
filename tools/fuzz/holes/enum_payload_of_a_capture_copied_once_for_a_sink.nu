// enum_payload_of_a_capture_copied_once_for_a_sink: a returned closure that gives the payload of a captured enum to a `sink` copied it twice, once as a capture and once as an enum's payload; the first copy leaked.
// One copy is made at each call.
// map: §7.6 | A2 | runs-clean | - | AGORA-1471: an enum's payload read out of a capture, given to a `sink` by a returned closure
$ `stdlib/core/string.nu`

: | P { One String Two i }

@ size sink String s → i { ^ ( string_len s ) }

@ mk → ( @ i ) {
    : P p @ P { One ( string_from `a text long enough for a block of its own` ) }
    ^ \ → i { ?? p { One s → { ^ ( size s ) } Two n → { ^ n } } }
}

@ main → i {
    : ( @ i ) f ( mk )
    ( nurl_println_int + ( f ) ( f ) )
    ^ 0
}
