// diag_name_before_type.nu — Go's and Rust's order, the name first: a type
// stands before the name it is for (AGORA-1380).

: P { x i }

@ parameter x i → i { ^ x }

@ a_struct p P → i { ^ 0 }

@ unnamed i → i { ^ 1 }

@ untyped x → i { ^ x }

@ closure → i { : g \ x i → i { ^ x } ^ ( g 1 ) }

@ closure_unnamed → i { : g \ i → i { ^ 1 } ^ ( g 1 ) }

@ main → i { ^ 0 }
