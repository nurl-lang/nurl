// result_field_of_a_call_s_result_handed_to_a_sink_runs_clean: AGORA-1501: `( eat . ( mkh ) f )`, f a `!A B`, A and B each with a destructor
// The rest of the temporary was dropped with zeros in the field, and B's destructor ran on them. compiler/tests/field_of_a_call_s_result_released_once.nu counts the destructors.
// map: §7.5 | A2 | runs-clean | - | AGORA-1501: a result with a destructor on both sides taken out of a call's result left zeros that were dropped
: A { i n }
: B { i n }

% Drop A { @ drop A a → v { ( nurl_print `dropA ` ) ( nurl_println_int . a n ) } }

% Drop B { @ drop B a → v { ( nurl_print `dropB ` ) ( nurl_println_int . a n ) } }

: H { ! A B f i k }

@ mkh → H { ^ @ H { @ !A B { T @ A { 5 } } 1 } }

@ eat sink ! A B x → i { ^ 1 }

@ main → i { ( nurl_println_int ( eat . ( mkh ) f ) ) ^ 0 }
