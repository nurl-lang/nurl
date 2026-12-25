// diag_wildcard_binds_nothing.nu — `_ x →`: which variant's payload `x` was
// nobody could say, and LLVM met a type of no size (AGORA-1380).

: | E { A i B Later }

: Later { i n }

@ f E e → i { ^ ?? e { A x → x _ y → 1 } }

@ g ? i e → i { ^ ?? e { T x → x _ y → y } }

@ main → i { ^ 0 }
