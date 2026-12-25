// diag_supertrait_on_an_impl.nu — which traits a trait needs is said where it
// is declared, not on an impl of it (AGORA-1380).

% Base [T] {
    @ base T x → i
}

% Show [T] : Base {
    @ show T x → i
}

% Base i {
    @ base i x → i { ^ x }
}

% Show : Base i {
    @ show i x → i { ^ x }
}

@ main → i { ^ ( show 1 ) }
