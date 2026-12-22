// `drop` called by hand on a type that has only the compiler's own glue: no
// `% Drop` names the type and the program defines no `drop`, so the call has
// no callee (AGORA-1437: it came out as a call of the glue with no result
// type, which only clang refused).
$ `stdlib/core/string.nu`

: Tag { i n }

% Drop Tag { @ drop sink Tag t → v {} }

@ main → i {
    : Tag t @ Tag { 1 }
    : String p ( string_from `abc` )
    ( drop p )
    ^ 0
}
