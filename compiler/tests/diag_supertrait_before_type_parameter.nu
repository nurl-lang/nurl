// diag_supertrait_before_type_parameter.nu — a trait's type parameter stands
// before the ':' (AGORA-1380).

% Base [T] {
    @ base T x → i
}

% Show : Base [T] {
    @ show T x → i
}

@ main → i { ^ 0 }
