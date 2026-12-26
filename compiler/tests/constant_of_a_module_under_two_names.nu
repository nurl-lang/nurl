// A constant's expression names a module's constant as the file does, above
// the constant it is read by and below it, when the module is imported
// plainly and under a name, and under a name alone.
$ `compiler/tests/private_constant_mod.nu`
$ `compiler/tests/private_constant_mod.nu` m
$ `compiler/tests/constant_under_one_name_mod.nu` n

: i A + B 1
: i B + m::OPEN 1
: i C m::OPEN
: i D + E 1
: i E n::MOD_K

@ main → i {
    ( nurl_println_int A )
    ( nurl_println_int C )
    ( nurl_println_int - D n::MOD_K )
    ^ ?? 1 { m::OPEN → 0 _ → 1 }
}
