// diag_raw_struct_refused_and_the_next.nu — `raw` belongs to its declaration:
// refused, it does not wait for the next (it was told 'raw' again at 0:0,
// AGORA-2027).
raw : Span Span { i lo }

: i LIMIT 3

@ main → i { ^ 0 }
