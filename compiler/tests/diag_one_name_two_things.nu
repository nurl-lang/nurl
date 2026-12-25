// diag_one_name_two_things.nu — at file scope a name is one function, one
// global or one variant of an enum: LLVM has one `@name` for them, and a use
// could mean either (AGORA-1380).

: | Shape { circle i square i }

@ circle i r → i { ^ r }

: i limit 5

@ limit → i { ^ 5 }

@ main → i { ^ 0 }
