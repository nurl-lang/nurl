// rc_whose_second_handle_is_named_gets_a_new_value_runs_clean: `: ~ ( Rc
// String ) v a = v ( mem_dup a ) = a ( mk )`: v has a handle of its own on
// the same block, so the store releases a's. It was given to v, and leaked
// (AGORA-1885).
// map: §2.4 | A2 | runs-clean | - | two handles of one block are two values
$ `stdlib/core/string.nu`
$ `stdlib/std/rc.nu`

@ mk → ( Rc String ) { ^ ( rc_new [String] ( string_from `some text on the heap, long` ) ) }

@ check i got i want → v { ? != got want { ( nurl_panic `probe check failed: count` ) } {} }

@ dup → v { : ~ ( Rc String ) a ( mk ) : ~ ( Rc String ) v a = v ( mem_dup a ) ( check ( rc_strong [String] v ) 2 ) = a ( mk ) ( check ( rc_strong [String] v ) 1 ) ( check ( rc_strong [String] a ) 1 ) }

@ clone → v { : ~ ( Rc String ) a ( mk ) : ~ ( Rc String ) v a = v ( rc_clone [String] a ) = a ( mk ) ( check ( rc_strong [String] v ) 1 ) }

@ owner_dup → v { : ~ ( Rc String ) a ( mk ) : ~ ( Rc String ) v a = a ( mem_dup a ) = a ( mk ) ( check ( rc_strong [String] v ) 1 ) }

@ main → i { ( dup ) ( clone ) ( owner_dup ) ( nurl_println `ok` ) ^ 0 }
