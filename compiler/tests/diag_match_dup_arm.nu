// diag_match_dup_arm.nu — two arms of one match name the same variant:
// the second could never run.
: | Color { Red Green Blue }

@ name Color c → i {
    ^ ?? c {
        Red → 1
        Green → 2
        Red → 3
        Blue → 4
    }
}

@ main → i {
    ^ ( name @ Color { Red } )
}
