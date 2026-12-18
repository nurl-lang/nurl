// diag_value_viewing_its_owners_released_part.nu — a binding given a value
// that holds a view of a part of its own old value (AGORA-1353). The
// assignment releases the old value, part and all, so the view points into
// freed memory: its read is refused. Three forms: the view in the literal,
// through a binding, and handed back by a call. (A handle of the binding
// whole, `= b ( wrap b )`, keeps the old value inside the new one: the keep
// rule. A handle of a part keeps nothing; main took it for the keep rule,
// accepted all three and read freed memory.)

$ `stdlib/core/string.nu`

: Pair {
    String own
    s txt
}

@ with_view s t → Pair { ^ @ Pair { ( string_from `b` ) t } }

@ in_the_literal → i {
    : ~ Pair p @ Pair { ( string_from `a` ) `` }
    = p @ Pair { ( string_from `b` ) ( string_data . p own ) }
    ( nurl_println . p txt )
    ^ 0
}

@ through_a_binding → i {
    : ~ Pair p @ Pair { ( string_from `a` ) `` }
    : s d ( string_data . p own )
    = p @ Pair { ( string_from `b` ) d }
    ( nurl_println . p txt )
    ^ 0
}

@ through_a_call → i {
    : ~ Pair p @ Pair { ( string_from `a` ) `` }
    = p ( with_view ( string_data . p own ) )
    ( nurl_println . p txt )
    ^ 0
}

@ main → i {
    ^ + + ( in_the_literal ) ( through_a_binding ) ( through_a_call )
}
