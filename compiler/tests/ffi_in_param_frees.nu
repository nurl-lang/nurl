// ffi_in_param_frees.nu — a string handed to a foreign parameter declared
// `in` is the caller's to release (AGORA-1088). A foreign function with no
// contract for a parameter may keep what it is given, so a caller's owner
// that reaches it is never released; one that only reads it during the
// call says `in`, and then nothing is kept. `t` below is owned on one
// path of `pick` and a view on the other: it is released only when no
// call it reaches may keep it.

$ `stdlib/core/string.nu`
$ `stdlib/core/posix.nu`

& `libc` @ nurl_alloc_count → i

& `libc` @ nurl_free_count → i

& `c` @ memchr in s hay i c i n → s

unsafe @ live → i { ^ - ( nurl_alloc_count ) ( nurl_free_count ) }

@ show s label i n → v { ( nurl_print label ) ( nurl_print `=` ) ( nurl_print ( nurl_str_int n ) ) ( nurl_print `\n` ) }

// Owned on one path, a view of its argument on the other.
@ pick s a b fresh → s {
    ? fresh { ^ ( nurl_str_cat a `x` ) } {}
    ^ a
}

// Reads `hay` through a foreign function that only reads it.
unsafe @ find_x s hay → i {
    ^ ? == 0 # i ( memchr hay 120 3 ) 0 1
}

@ main → i {
    : i before ( live )
    : ~ i k 0
    : ~ i hits 0
    ~ < k 1000 {
        : s t ( pick `ab` T )
        = hits + hits ( find_x t )
        = k + k 1
    }
    ( show `found` hits )
    ( show `kept through memchr` - ( live ) before )
    : i mid ( live )
    = k 0
    ~ < k 1000 {
        : s n ( pick `NURL_NO_SUCH_CONSTANT` T )
        = hits + hits ( posix_const n )
        = k + k 1
    }
    ( show `kept through a stdlib wrapper` - ( live ) mid )
    ^ 0
}
