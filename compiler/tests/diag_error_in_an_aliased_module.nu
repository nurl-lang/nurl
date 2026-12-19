// An error inside a module imported under an alias is reported on the
// module's own line, at its own column (AGORA-1372). The alias rewrites
// the module's names (`Thing` is read as `geo__Thing`), and the excerpt
// and the caret used to come from that rewritten text, shifted right by
// each prefix before the error.
$ `compiler/tests/diag_error_in_an_aliased_module_mod.nu` geo

@ main → i { ^ 0 }
