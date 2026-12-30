// diag_unsafe_on_a_type.nu — `unsafe` before a type, a constant or an import has
// nothing to vouch for: it was taken without a word, and marked the next
// foreign declaration (AGORA-2125).

unsafe : P { i x }

@ main → i {
    : P p @ P { 1 }
    ^ . p x
}
