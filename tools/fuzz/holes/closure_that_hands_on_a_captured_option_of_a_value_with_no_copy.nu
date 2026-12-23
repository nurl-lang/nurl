// closure_that_hands_on_a_captured_option_of_a_value_with_no_copy: AGORA-1492: `: ?N z …  : ( @ i ) g \ → i { ^ ( eat z ) }`, N a type of numbers with a destructor
// The env does not take an option over, so the closure's callee and the binding both ran the destructor.
// map: §7.5 | A2 | rejected | - | AGORA-1492: a closure that hands a captured option of a value with no copy to a `sink`
: N { i n }

% Drop N { @ drop sink N h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ eat sink ? N h → i { ^ ?? h { T q → . q n F → 0 } }

@ main → i { : ?N z @ ?N { T @ N { 1 } } : ( @ i ) g \ → i { ^ ( eat z ) } ^ - ( g ) 1 }
