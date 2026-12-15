// An option matched with a `None` arm (AGORA-1187): nurlc binds its `_` to
// the payload slot of `None`, which holds no value and is named nowhere
// else; the binding is the `None` side, a number (`.getl`), and the
// owned String of the `Some` arm is read and dropped as usual.
$ `stdlib/core/string.nu`

@ pick i k → ?String {
    ? == k 0 { ^ @ ?String { F } } {}
    ^ @ ?String { T ( string_from `abc` ) }
}

@ main → i {
    : ?String o ( pick 1 )
    ^ ?? o {
        T s → - ( string_len s ) 3
        F _ → 1
    }
}
