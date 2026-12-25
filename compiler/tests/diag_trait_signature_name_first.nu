// diag_trait_signature_name_first.nu — the receiver is a parameter as any:
// its type, then its name (AGORA-1380).

% Size [T] {
    @ size self T → i
}

@ main → i { ^ 0 }
