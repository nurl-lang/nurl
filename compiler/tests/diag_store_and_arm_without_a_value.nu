// diag_store_and_arm_without_a_value.nu — a field store with no value took the
// `^ …` of the next line for it, and returned; an arm with no body took the
// next arm's pattern (AGORA-1380).

: P { i x i y }

@ next_line P p → i {
    : ~ P q p
    = . q x
    ^ . q x
}

@ element [i a → i {
    : ~ [i b a
    = . b 0
    ^ . b 0
}

@ same_line P p → i {
    : ~ P q p
    = . q x ^ 3
}

@ arm ? i o → i {
    ?? o {
        T v →
        F → 0
    }
}

@ main → i { ^ 0 }
