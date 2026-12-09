// closure_literal_lent_field_copied.nu — a closure's returned literal keeps
// a field lent from a binding that another field moves in: the lent field
// is copied, as in a function (agora #189, lit_moved_and_lent_copied_ok).
// The borrow walk judged a closure's result as it is and refused it; the
// ownership engine, which decides since AGORA-877, copies it as it does in
// a function.
$ `stdlib/core/string.nu`

: Two { String a String b }

@ same String x → String { ^ x }

@ main → i {
    : ( @ Two ) f \ → Two {
        : String t ( string_from `def` )
        ^ @ Two { t ( same t ) }
    }
    : Two w ( f )
    ^ ( string_len . w b )
}
