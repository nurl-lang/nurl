// diag_dead_value.nu — a statement that makes a value nothing takes: a
// name, an operator expression, a cast, a field read, a literal. It has no
// effect, so it is a mistake: often the operand of an operator on the line
// before that is one short. It was a warning for all but a literal
// (AGORA-1380).

: Pt { i x i y }

@ a_name i a → i {
    a
    ^ 0
}

@ an_operator i a → i {
    + a 1
    ^ 0
}

@ a_cast i a → i {
    # i8 a
    ^ 0
}

@ a_field Pt p → i {
    . p x
    ^ 0
}

@ a_literal → i {
    5
    ^ 0
}

@ a_struct → i {
    @ Pt { 1 2 }
    ^ 0
}

// At the line of the block's last statement.
@ a_block_of_its_own i a → i {
    {
        : i u + a 3
        u
    }
    ^ 0
}

// Taken: the value of a block that a binding takes, one that a function
// falls off with, and a block that ends in an assignment.
@ taken i a → i {
    : i b ? > a 0 { + a 10 } { 0 }
    : ~ i c 0
    {
        : i t + a 2
        = c t
    }
    + b c
}

@ main → i { ^ ( taken 5 ) }
