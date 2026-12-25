// The arms that `\` stands for are the compiler's own text. An error in them, here
// from a callee whose declared type did not parse, shows the line of the `\`.
: W { s v }

: | E { Bad i }

@ parse i k → !i i E {
    ? > k 0 { ^ @ !i E { F @ E { Bad k } } } {}
    ^ @ !i E { T k }
}

@ fill inout W w i k → !i E {
    : i x \ ( parse k )
    = w @ W { `read` }
    ^ @ !i E { T x }
}

@ main → i { ^ 0 }
