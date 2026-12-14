$ `stdlib/core/string.nu`

// AGORA-1253: an immutable binding of an owned raw text (`: s b a`) is a
// view of it, as nurlc binds it: no copy, no move; `a` stays the owner,
// read after `b`, and is freed at its scope's end.

@ main → i {
    : s a ( nurl_str_cat `ab` `cd` )
    : s b a
    ^ + ( nurl_str_len b ) ( nurl_str_len a )
}
