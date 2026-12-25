// block_in_a_block_assigned_reads_its_name_after_the_value_went_on: `= z { {
// a } } = z ( mk 8 )`: z takes a's value over, as with `= z { a }`, and its
// next value releases it; a was read (AGORA-1886).
// map: §7.6 | A2 | rejected | - | a block that ends in a block stands for the name inside
$ `stdlib/core/string.nu`

@ mk i n → String { ^ ( string_from `some text on the heap, long` ) }

@ f → i { : String a ( mk 1 ) : ~ String z ( mk 7 ) = z { { a } } = z ( mk 8 ) ^ ( string_len a ) }

@ main → i { ( nurl_println_int ( f ) ) ^ 0 }
