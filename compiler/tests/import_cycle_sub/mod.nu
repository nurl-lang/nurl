// fixture: module; the imported half of import_cycle_main: imports the main
// file back through `../import_cycle_main.nu`, a path spelling that realpath
// resolves to the same canonical key as the command-line file. Nothing is
// wrong with THIS file alone — the duplicate only appeared once the cycle
// closed back onto the command-line file (AGORA-1907).
$ `../import_cycle_main.nu`

@ fb → i {
    ^ 42
}
