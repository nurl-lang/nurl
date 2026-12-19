### Fixed

- **An instance of a generic that no declaration names is a compile error where it is written** (AGORA-1367). `( Box A )` in a file that does not import `stdlib/core/box.nu`, a misspelt `( Bax A )`, `( Foo A )` of a plain struct `Foo`, or `( geo::Piar A )` behind an import alias all compiled without a word. The LLVM verifier then refused the module with "Cannot allocate unsized type" and no source position.
  - The parser's unknown-generic check was skipped whenever a type argument was *spelled* like a type parameter (`A`, `T2`), even when a declared struct of that name made it concrete. It is now skipped only for an argument that no name in scope binds, the test the on-demand instantiation beside it already used.
  - In a module that declares no generic at all, every instance is now of an unknown generic. Before, the missing table skipped the check.
  - A generic behind an import alias is named as written, `'( Geo::Piar … )'`, not by its lowered `Geo__Piar`, and the message says the aliased module declares none instead of suggesting an import.
  - The diagnostic points at the type application itself, where the arity check beside it points, not at the token after it (`diag_missing_import_hint`'s caret moved from after `( Vec i )` to its `(`).

  In-repo code needed no change: the corpus, the 86 package entries and every example compile as before. Tests: `diag_generic_instance_of_an_undeclared_generic`, `diag_generic_instance_of_a_misspelt_generic`, `diag_generic_instance_of_a_plain_struct`, `diag_generic_instance_of_a_misspelt_aliased_generic`, `generic_struct_under_a_capital_alias_as_a_field`.
