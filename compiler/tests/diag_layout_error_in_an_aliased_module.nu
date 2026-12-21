// An error the layout pre-pass raises in a module imported under an alias
// is reported at the module's own column (AGORA-1417). The alias rewrites
// the names before it on the line (`Pair` is read as `geo__Pair`), so the
// column in the rewritten text is another one; and the line begins inside
// a multi-line string, so it cannot be read token by token either.
$ `compiler/tests/diag_layout_error_in_an_aliased_module_mod.nu` geo

@ main → i { ^ 0 }
