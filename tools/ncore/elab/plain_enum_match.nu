// (AGORA-1305) A match on an enum whose variants carry nothing: its arms
// nest in a chain of choices the model does not tell apart (`.ite .any`),
// in variant order, as the translator nests them; a variant with no arm of
// its own runs the default after the chain. C.Elab's goPmatch. (The
// standard library's `parse_err_msg` is such a function: a program taking
// it in is the kernel's term too.)
: | Pe { Bf Ov Un }

@ pe_msg Pe e → s {
    ^ ?? e {
        Bf → `bad format`
        Ov → `overflow`
        Un → `underflow`
    }
}

@ pe_num Pe e → i {
    ^ ?? e {
        Ov → 2
        _ → 7
    }
}

@ main → i {
    ( nurl_print ( pe_msg # Pe 1 ) )
    ^ - ( pe_num # Pe 1 ) 2
}
