// diag_match_several_variants.nu — an arm of several variants, `A | B → …`,
// binds no payload and tests none: each variant's is another value. It was
// read as a payload that lacks its arrow, or blamed on the other variant.

: | E { A i B i C }

@ binds_the_first E e → i { ?? e { A x | B x → 1 C → 2 } }

@ binds_the_last E e → i { ?? e { A | B x → 1 C → 2 } }

@ tests_the_first E e → i { ?? e { A 1 | C → 1 _ → 2 } }

@ tests_the_last E e → i { ?? e { C | A 1 → 1 _ → 2 } }

@ main → i { ^ 0 }
