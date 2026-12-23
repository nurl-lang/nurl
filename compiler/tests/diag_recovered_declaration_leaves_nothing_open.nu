// An operator or an initialiser that is one operand short is named when the
// statement after it cannot be read. A declaration given up on leaves none of
// that behind: the later ones here have errors of their own, and none says that
// an operator, or a binding, of an earlier function took in its statement.
@ short_operator i x → i {
    ^ + x
}

@ short_binding i y → i {
    : i z
}

@ unknown_call → i {
    : i w ( no_such_fn 1 )
    ^ w
}

@ unknown_name → i {
    ^ w
}

@ main → i { ^ 0 }
