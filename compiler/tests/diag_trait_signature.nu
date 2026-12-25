// diag_trait_signature.nu — a method's signature in a trait is a function's:
// each parameter's type, then its name (AGORA-1380).

% Show [T] {
    @ show T → s
}

@ main → i { ^ 0 }
