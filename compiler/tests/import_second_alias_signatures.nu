// import_second_alias_signatures.nu: a library that knows a module by an alias of
// its own (`m`) writes `m::Point` in what it declares, and the program imports the
// module plainly: a parameter's type, a default, a trait's signature and its default
// method are kept as text and read again, and each names the program's `Point`
// (AGORA-1907; the parameter was another type, `m::Point`, that nothing made).

$ `compiler/tests/alias_rewrite_types_mod.nu`
$ `compiler/tests/import_second_alias_signatures_mod.nu`

@ main → i {
    : Point q ( moved ( make_point 1 2 ) )
    ( nurl_println_int . q x )
    ( nurl_println_int ( second [i] 9 ( make_point 3 4 ) ) )
    ( nurl_println_int ( sized 5 ) )
    : Dot d @ Dot { 6 }
    ( nurl_println_int + ( reach d ( make_point 7 8 ) ) ( home d ) )
    ^ 0
}
