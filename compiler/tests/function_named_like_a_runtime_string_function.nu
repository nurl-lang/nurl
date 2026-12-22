// A program that defines a function of a runtime string function's name means
// its own, and what it hands back is what its body says (AGORA-1436). The
// compiler marks the runtime's `nurl_str_int`, `nurl_read_line`, … as handing
// back a fresh string. Applied by name to a program's own function, the mark
// had the caller free a literal or a string it had only lent.

@ nurl_str_cat s a s b → s { ^ b }

@ nurl_str_cat3 s a s b s c → s { ^ a }

@ nurl_str_int i n → s { ^ ?? n { 0 → `none` 1 → `one` _ → `many` } }

@ nurl_read_line → s { ^ `a line of the program's own` }

@ main → i {
    : ~ i n 0
    ~ < n 3 {
        : s w ( nurl_str_int n )
        : s x ( nurl_str_cat w `other` )
        : s y ( nurl_str_cat3 w x `third` )
        ( nurl_print w ) ( nurl_print ` ` )
        ( nurl_print x ) ( nurl_print ` ` )
        ( nurl_print y ) ( nurl_print `\n` )
        = n + n 1
    }
    ( nurl_print ( nurl_read_line ) ) ( nurl_print `\n` )
    ^ 0
}
