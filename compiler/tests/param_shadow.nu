// param_shadow.nu — a `:` binding may take the name of a parameter: its
// right side reads the parameter, what follows reads the binding. Nothing is
// printed about it in a normal compile; `--lint` says so (lint_param_shadow).

@ shadowing i z → i {
    : i z + z 7
    ^ z
}

@ fine i z → i {
    : i zz + z 7
    ^ zz
}

@ main → i {
    ( nurl_print `shadow=` )
    ( nurl_print ( nurl_str_int ( shadowing 723 ) ) )
    ( nurl_print `\nfine=` )
    ( nurl_print ( nurl_str_int ( fine 723 ) ) )
    ( nurl_print `\n` )
    ^ 0
}
