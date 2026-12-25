// diag_field_unnamed.nu — a field is its type and then its name. Without a
// name the next type was read as one, or the field had none (AGORA-1380).

: P { i x i }

: Q { i i y }

: R [T] { T }

@ main → i { ^ 0 }
