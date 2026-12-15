$ `stdlib/std/time.nu`

// AGORA-1187: a library function the program calls whose own body calls
// another function the program takes in (`elapsed_ms_since` calls
// `monotonic_ns`, which `main` calls too) is taken in as a stub that names
// that callee, `(.letcall 0 g [] .skip)`: a real body, which makes the
// call, completes it (C.Completes asks the same calls). Before, it was left
// out of the program, and `main`'s call of it was refused.

@ waited i t0 → i { ^ ( elapsed_ms_since t0 ) }

@ main → i {
    : i t0 ( monotonic_ns )
    : i ms ( waited t0 )
    ? < ms 0 { ^ 1 } {}
    ^ 0
}
