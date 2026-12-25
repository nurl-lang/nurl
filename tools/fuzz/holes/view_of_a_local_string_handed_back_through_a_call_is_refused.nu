// view_of_a_local_string_handed_back_through_a_call_is_refused: `: s r ( string_data l )  ^ ( same r )`, l a local String, same handing its argument back
// Closed (AGORA-1757): what a call lends out of a local it is given by name is copied where it is handed back; given a view of one, the call lends that view, which ends with the local.
// v0.105.0: AddressSanitizer: heap-use-after-free.
// map: §2.8 | A2 | rejected | - | AGORA-1757: a view of a local, handed back by a call
$ `stdlib/core/string.nu`

@ same s x → s { ^ x }

@ go → s { : String l ( string_from `a text of its own, long enough for the heap` ) : s r ( string_data l ) ^ ( same r ) }

@ main → i { ( nurl_println ( go ) ) ^ 0 }
