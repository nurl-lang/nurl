// diag_conditional_with_one_block.nu — a `?` statement whose block runs on
// needs its second one (AGORA-1380). Without it the statement on the next
// line was the else branch: `( nurl_println_int 2 )` ran only where the
// condition was false, and nothing said so.

@ next_line i x → i {
    ? > x 3 { ( nurl_println_int 1 ) }
    ( nurl_println_int 2 )
    ^ 0
}

@ at_the_end i x → v {
    ? > x 3 {
        ( nurl_println_int 1 )  // (the block's own `}` is the place)
    }
}

@ before_a_binding i x → i {
    ? > x 3 { ( nurl_println_int 1 ) }
    : i y 2
    ^ y
}

@ a_value i x → i {
    : i y ? > x 3 { 1 }
    ^ y
}

@ closed_twice i x → i {
    ? > x 3 {
        ( nurl_println_int 1 )
    } } {}
^ 0
}

// (These are whole: a block that returns, an else branch on its line, and a
// `?` that is its block's value.)
@ early i x → i {
    ? > x 3 { ^ 1 }
    ^ 0
}

@ beside i x → i {
    ? > x 3 { ^ 1 } ^ 0
}

@ value i x → i {
    ? > x 3 { + x 1 }
    x
}

@ main → i { ^ 0 }
