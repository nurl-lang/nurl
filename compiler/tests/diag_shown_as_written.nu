// diag_shown_as_written.nu — a type in a message is spelled as a program
// spells it: a vector register's, a closure's `inout` parameter (AGORA-2027).

unsafe @ a_register → i { : v256 r ( nurl_v256_set64 # u64 1 # u64 2 # u64 3 # u64 4 ) ^ ( r 1 ) }

@ a_closure → i { : ( @ v inout f ) g \ inout ? i p → v {} ^ 0 }

@ main → i { ^ 0 }
