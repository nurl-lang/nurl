$ `stdlib/core/string.nu`

// AGORA-1243: an immutable binding of a literal, printed and measured. The
// certificate's term binds the literal's static text (`.slit`); AGORA-1252:
// so does the functional model's, with the literal's bytes (`.slit [..]`),
// which F's value layer reads through the static block, so F.model holds
// of the term the binary runs.

@ main → i {
    : s a `hello`
    ( nurl_println a )
    ^ ( nurl_str_len a )
}
