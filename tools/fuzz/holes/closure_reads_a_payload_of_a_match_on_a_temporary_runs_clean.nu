// closure_reads_a_payload_of_a_match_on_a_temporary_runs_clean: a closure
// that only reads a, or gives away what a name of a was given since
// (AGORA-1883).
// map: §2.11 | A2 | runs-clean | - | the closure reads the payload, or gives a value of its own
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

: | EN { V H W i }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ mken i n → EN { ^ @ EN { V ( mkh n ) } }

@ ush H h → i { ^ + . h n ( string_len . h t ) }

@ eath sink H h → i { ^ ( ush h ) }

@ f → i { ?? ( mken 1 ) { V a → { : ( @ i ) g \ → i { ^ ( ush a ) } : ~ H z a = z ( mkh 7 ) : ( @ i ) h \ → i { ^ ( eath z ) } ^ + ( g ) ( h ) } W k → { ^ k } } }

@ main → i { ( nurl_println_int ( f ) ) ^ 0 }
