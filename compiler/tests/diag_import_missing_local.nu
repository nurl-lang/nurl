// diag_import_missing_local.nu — a '$' import of a program file that does
// not exist. A library path ('stdlib/…') is looked for in the selected
// library only and has its own message (diag_import_missing.nu); any
// other path is tried beside the importing file, in the working
// directory and under $NURL_STDLIB, and the message names that order.

$ `no_such_helper.nu`

@ main → i {
    ^ 0
}
