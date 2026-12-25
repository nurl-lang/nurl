// binding_given_a_block_that_ends_in_a_copy_owns_it_runs_clean: `= z { (
// mem_dup a ) }`: z owns the copy, as with `= z ( mem_dup a )`. It was taken
// for a borrow, and leaked (AGORA-1885).
// map: §2.4 | A2 | runs-clean | - | a copy is its receiver's
$ `stdlib/core/string.nu`

@ mk i n → String { ^ ( string_from `some text on the heap, long` ) }

@ f → i { : String a ( mk 1 ) : ~ String z ( mk 7 ) = z { ( mem_dup a ) } : i n ( string_len z ) = z { : i k 1 { ( mem_dup a ) } } = z ( mk 8 ) = z { ( mem_dup a ) } ^ + n ( string_len z ) }

@ main → i { ( nurl_println_int ( f ) ) ^ 0 }
