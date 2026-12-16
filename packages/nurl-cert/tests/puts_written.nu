// (AGORA-1187) libc's `puts`, a text and a newline on stdout as `nurl_println`'s
// write: a literal (no statement) and an owned text (its read checked live).

@ main → i {
    ( puts `hello` )
    : s t ( nurl_str_int 42 )
    ( puts t )
    ^ 0
}
