// option_parameter_handed_back_in_an_option: a parameter that is an option, handed back as the payload of another, `^ @ ??T { T o }`, was neither lent nor copied: the caller and its caller both released it.
// The result lends the parameter, as `^ o` does.
// map: §7.6 | A2 | runs-clean | - | AGORA-1471: an option parameter returned as the payload of an option
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

@ txt → String { ^ ( string_from `a text long enough for a block of its own` ) }

@ wrapped ? String o → ?? String { ^ @ ?? String { T o } }

@ size ? String o → i {
    ?? ( wrapped o ) {
        T q → { ?? q { T s → { ^ ( string_len s ) } F → {} } }
        F → {}
    }
    ^ 0
}

@ main → i {
    : ?String o @ ?String { T ( txt ) }
    ( nurl_println_int ( size o ) )
    ( nurl_println_int ( size o ) )
    ^ 0
}
