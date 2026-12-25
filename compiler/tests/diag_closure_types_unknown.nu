// diag_closure_types_unknown.nu — a closure's parameter and result types are
// looked up as a function's are: LLVM refused the module (AGORA-1380).

@ parameter → i { : g \ Foo x → i { ^ 1 } ^ 0 }

@ result → i { : g \ i x → Foo { ^ 1 } ^ 0 }

@ option → i { : g \ i x → ?Foo { ^ @ ?Foo { F } } ^ 0 }

@ nothing → i { : g \ v x → i { ^ 1 } ^ 0 }

@ main → i { ^ 0 }
