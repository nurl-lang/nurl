// (AGORA-1299) `\` on a result: where the call answers the error, the
// function hands it back at once (nurlc binds its payload to a slot of no
// type, the result's to say: `.getl`, the error), else it goes on with the
// value. Every function proved.

@ parse i n → !i i {
    ? < n 0 { ^ @ !i i { F n } } {}
    ^ @ !i i { T * n 2 }
}

@ twice i n → !i i {
    : i a \ ( parse n )
    ^ ( parse a )
}

@ main → i {
    ?? ( twice 3 ) {
        T v → { ^ - v 12 }
        F e → { ^ 1 }
    }
}
