// diag_raw_operations.nu — operations of `unsafe` code on what they do not
// take: a volatile store through a number, a field that the struct behind a
// pointer has not, a struct with a raw string of its own given to a `sink`.

: P { i x }
: E { [i a s b }

unsafe @ store i a → v { ( volatile_store a 5 ) }

unsafe @ field * P a → v { = . a nosuch 5 }

@ eat sink E e → v {}

unsafe @ given → v { : E e @ E { [i | 1 2] ( nurl_str_int 5 ) } ( eat e ) }

@ main → i { ^ 0 }
