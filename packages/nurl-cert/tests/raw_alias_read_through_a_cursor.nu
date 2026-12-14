$ `stdlib/core/string.nu`

// AGORA-1253: a mutable cursor (`: ~ s c b`) over an immutable alias of an
// owned raw text (`: s b a`, a view of it) is a copy of that view, as a
// view's binding is: there is no buffer of `b`'s own to borrow.

@ main → i {
    : s a ( nurl_str_cat `a` `b` )
    : s b a
    : ~ s c b
    ^ ( nurl_str_len c )
}
