// (AGORA-1305) A library function whose body is whole (`int_gcd`) calls
// another (`int_abs`) that the program's own code does not call: reading
// library bodies, the term takes both in, so `main` is numbered after
// them. Drops.lean's slot maps number the functions as the term does (the
// module made again as that translation made it, `tolean_mod_settled`'s
// `bodies`): `main`'s graph is embedded (before: numbered as if the
// program called only `int_gcd`, it was read against another function's
// variables and left out).
$ `stdlib/std/int.nu`
$ `stdlib/core/vec.nu`

@ main → i {
    : ~ ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v ( int_gcd 12 18 ) )
    ^ - ( vec_len [i] v ) 1
}
