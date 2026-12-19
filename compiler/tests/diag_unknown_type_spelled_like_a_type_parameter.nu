// A type argument spelled like a type parameter (`Q`) that nothing
// declares - no struct, no enum, no generic's parameter list - is an
// unknown type (AGORA-1371). Taken for a still-abstract parameter, `( Vec Q )`
// was neither checked nor made, and the module referenced a type nothing
// defines: "invalid indices for extractvalue" from clang.
$ `stdlib/core/vec.nu`

: B { ( Vec Q ) a }

@ main → i {
    : ( Vec B ) v ( vec_new [B] )
    ^ ( vec_len [B] v )
}
