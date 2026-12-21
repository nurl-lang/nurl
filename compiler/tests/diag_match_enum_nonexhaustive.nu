// diag_match_enum_nonexhaustive.nu — a match over an enum with no arm
// for one of its variants and no wildcard: every variant must be handled.
: | Color { Red Green Blue }

@ name Color c → i {
    ^ ?? c {
        Red → 1
        Blue → 3
    }
}

@ main → i {
    ^ ( name @ Color { Red } )
}
