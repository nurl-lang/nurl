// second_handle_of_an_rc_handed_back_by_a_name_runs_clean: `: ~ ( Rc String )
// v a = v ( mem_dup a ) ^ v`, and `: ( Rc String ) y v ^ y`: v hands back its
// own handle, and a releases its. Both were taken for given away
// (AGORA-1885).
// map: §2.4 | A2 | runs-clean | - | two handles of one block are two values
$ `stdlib/core/string.nu`
$ `stdlib/std/rc.nu`

@ mk → ( Rc String ) { ^ ( rc_new [String] ( string_from `some text on the heap, long` ) ) }

@ check i got i want → v { ? != got want { ( nurl_panic `probe check failed: count` ) } {} }

@ name → ( Rc String ) { : ~ ( Rc String ) a ( mk ) : ~ ( Rc String ) v a = v ( mem_dup a ) ^ v }

@ second → ( Rc String ) { : ~ ( Rc String ) a ( mk ) : ~ ( Rc String ) v a = v ( mem_dup a ) : ( Rc String ) y v ^ y }

@ main → i { : ( Rc String ) p ( name ) : ( Rc String ) q ( second ) ( check ( rc_strong [String] p ) 1 ) ( check ( rc_strong [String] q ) 1 ) ( nurl_println `ok` ) ^ 0 }
