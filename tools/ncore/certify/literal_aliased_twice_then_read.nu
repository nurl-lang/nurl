$ `stdlib/core/string.nu`

// AGORA-1243: a literal bound immutably and aliased twice (`: s b a`,
// `: s c b`): each is a view of the static text, read after the others.

@ main → i {
    : s a `literal`
    : s b a
    : s c b
    ^ + ( nurl_str_len c ) ( nurl_str_len a )
}
