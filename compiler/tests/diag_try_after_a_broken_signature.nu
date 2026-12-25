// The arms that `\` stands for are the compiler's own text. An error in them, here
// from a callee whose declared type did not parse, shows the line of the `\`.
$ `stdlib/core/string.nu`

: | E { Bad i }

@ parse i k → !i i E {
    ? > k 0 { ^ @ !i E { F @ E { Bad k } } } {}
    ^ @ !i E { T k }
}

@ twice i k → !i E {
    : String b ( string_from `owned while the callee fails` )
    : i x \ ( parse k )
    ^ @ !i E { T + x ( string_len b ) }
}

@ main → i { ^ 0 }
