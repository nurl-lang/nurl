// trait_object_in_a_literal_argument_released_once: `( f @ Held { ( dyn Say @ Dog { ( mk ) } ) 2 } )`: the call released the String that the box had taken over, and the box, which released it again. A literal in a block, `( f { @ Text { ( mk ) 1 } } )`, was released by nobody.
// Closed: a literal inside what makes a field, a box, a block or an arm, is no part of the argument, and a block that ends in a literal is a temporary of the call (agora #1816).
// main (before this PR): ASan heap-use-after-free; LeakSanitizer.
// map: §7.6 | A2 | runs-clean | - | a trait object in a literal argument; a literal in a block argument
$ `stdlib/core/string.nu`

% Say [T] { @ say T x → i }

: Dog { String nm }

% Say Dog { @ say Dog d → i { ^ ( string_len . d nm ) } }

: Held { % Say w i k }

: Text { String s i k }

: Outer { Text t i k }

@ mk → String { ^ ( string_from `a string long enough for the heap` ) }

@ heard Held h → i { ^ + ( say . h w ) . h k }

@ taken sink Held h → i { ^ ( say . h w ) }

@ read Text t → i { ^ + ( string_len . t s ) . t k }

@ inner Outer o → i { ^ ( read . o t ) }

@ main → i {
    : i a ( heard @ Held { ( dyn Say @ Dog { ( mk ) } ) 2 } )
    : i b ( taken @ Held { ( dyn Say @ Dog { ( mk ) } ) 2 } )
    : i c ( read { @ Text { ( mk ) 1 } } )
    : i d ( inner @ Outer { { @ Text { ( mk ) 1 } } 3 } )
    : i e ( heard ? > a 0 @ Held { ( dyn Say @ Dog { ( mk ) } ) 4 } @ Held { ( dyn Say @ Dog { ( mk ) } ) 5 } )
    ( nurl_println_int + + a b + + c d e )
    ^ 0
}
