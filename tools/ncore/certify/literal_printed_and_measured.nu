$ `stdlib/core/string.nu`

// AGORA-1243: an immutable binding of a literal, printed and measured. The
// certificate's term binds the literal's static text (`.slit`); the
// functional model's, whose value layer has no static block, keeps a
// buffer of its own (`.text`), which erases to the same term as its plain
// translation, so F.model still holds.

@ main → i {
    : s a `hello`
    ( nurl_println a )
    ^ ( nurl_str_len a )
}
