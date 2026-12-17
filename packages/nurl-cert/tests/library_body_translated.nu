// (AGORA-1305) A library function whose body the IR holds whole (its
// flags say no raw memory and no foreign function) is translated as the
// program's own are, not assumed: `parse_err_msg` (a match of an enum of
// variants that carry nothing, handing back static text) and `env_args_count`
// (over `nurl_argv_count`, a B row). The program is unconditional, every
// function proved, the term the kernel's own (before: conditional, both
// assumed by stubs).
$ `stdlib/core/errors.nu`
$ `stdlib/ext/env.nu`

@ main → i {
    ( nurl_print ( parse_err_msg # ParseErr 1 ) )
    ^ - ( env_args_count ) 1
}
