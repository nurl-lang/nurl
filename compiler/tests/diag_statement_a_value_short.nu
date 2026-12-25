// diag_statement_a_value_short.nu — a statement that ends before it has all
// its values is reported where it stands, not where the next one starts
// (AGORA-1380).

@ assignment i y → i {
    : ~ i z 0
    = z
}

@ binding i y → i {
    : i z
    : i k 5
    ^ k
}

@ mutable_text → s {
    : ~ s t
    ^ t
}

@ stray i y → i { ^ → y }

@ cast i y → i {
    : ~ i z 0
    = z # i
}

: P { i x }

@ field P p → v {
    : ~ P q p
    = . q x
}

@ match i o → i {
    ??
}

@ loop i o → v {
    ~
}

@ closure i o → v {
    \
}

@ try i y → v {
    : ~ i z 0
    = z \
}

@ main → i { ^ 0 }
