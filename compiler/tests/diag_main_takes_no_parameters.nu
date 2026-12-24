// diag_main_takes_no_parameters.nu — nothing calls `main` with arguments, so a
// parameter held whatever its register did. (AGORA-1770)

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ main ( Vec String ) args → i { ^ ( vec_len [String] args ) }
