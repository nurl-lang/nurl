// import_cycle_main.nu — regression for AGORA-1907: the file given on the
// command line was never marked under its canonical key in the import dedup
// lists, so an import cycle that led back to it compiled it a second time
// as an import, and every function in it was reported as a duplicate.
//
// The cycle: this file imports import_cycle_sub/mod.nu, which imports this
// file back through `../import_cycle_main.nu` — a different spelling of the
// same path, resolved to one canonical key by realpath. Before the fix, the
// second pass over this file (as an import of the module) re-scanned and
// re-parsed every declaration, and scan_fn_sigs reported
// "duplicate function '@ fa'".
$ `compiler/tests/import_cycle_sub/mod.nu`

@ fa → i {
    ^ ( fb )
}

@ main → i {
    ( nurl_println_int ( fa ) )
    ^ 0
}
