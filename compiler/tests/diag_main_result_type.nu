// diag_main_result_type.nu — `main` hands back `i` or `v`: any other value was
// released by nobody. (AGORA-1770)

$ `stdlib/core/string.nu`

@ main → String { ^ ( string_from `abc` ) }
