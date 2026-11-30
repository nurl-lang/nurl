// The packed layout (vec_with_cap_packed, vec_split_off_packed) keeps its
// elements 24 bytes into a block: aligned to 8 and no more. Instantiated
// with an element aligned to 16 — a struct holding a v128 — it is a compile
// error in the library (mem_align_at_most, AGORA-1066), not an aligned
// vector access at an address ≡ 8 mod 16 at run time.
$ `stdlib/core/vec.nu`

: Lane { v128 x i tag }

unsafe @ scratch → i {
    : ( Vec Lane ) v ( vec_with_cap_packed [Lane] 4 )
    ^ ( vec_len [Lane] v )
}

@ main → i {
    ( nurl_println_int ( scratch ) )
    ^ 0
}
