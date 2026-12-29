// diag_name_that_is_no_type.nu — a function's name, a generic's bare name or a
// name nothing declares, where a type stands: each was a module LLVM refuses,
// or no error at all (AGORA-2022).
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Box [T] { T v }

: D [T] { T v }

: Held { string_from o }

// (A generic's parameters are names inside it, not beside it: AGORA-2027.)
: Two [A B] { A a B b }

: Beside { A x }

@ beside B x → i { ^ 0 }

@ mk → String { ^ ( string_from `a` ) }

@ in_a_literal → i { : r @ mk { 1 } ^ 0 }

@ undeclared_in_a_literal → i { : r @ Bxo { 1 } ^ 0 }

@ an_argument ( Box mk ) b → i { ^ 0 }

@ an_argument_of_one ( Box ( Vec Strnig ) ) b → i { ^ 0 }

@ behind_a_mark ( Box ? Strnig ) b → i { ^ 0 }

@ a_bare_generic ( Box Vec ) b → i { ^ 0 }

@ a_bare_generic_of_one_letter ( D D ) b → i { ^ 0 }

@ of_a_call → i { : xs ( vec_new [Strnig] ) ^ 0 }

// (A text is reported on the line it starts on.)
@ f64_of f x → i { ^ 0 }

@ of_lines → i {
    ^ ( f64_of `one
two` )
}

@ main → i { ^ 0 }
