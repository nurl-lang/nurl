// A copy `nurl_strdup` makes in safe code is the caller's own: the drops
// free it as they free nurl_str_cat's (AGORA-1206). Left unowned, `k`
// leaked - LSan in the sanitizer corpus - while A2, which nurl-cert proves
// M.leak on, frees it at its scope's end. In a loop, reassigned, handed
// to a call that reads it, and handed back from a function.
$ `stdlib/core/string.nu`

@ copy s v → s { ^ ( nurl_strdup v ) }

@ main → i {
    : String t ( string_from `abc` )
    : s v ( string_data t )
    : ~ i n 0
    : ~ i k 0
    ~ < k 3 {
        : s c ( nurl_strdup v )
        : ~ s d ( copy c )
        = d ( nurl_strdup c )
        = n + n + ( nurl_str_len c ) ( nurl_str_len d )
        = k + k 1
    }
    ( nurl_println_int n )
    ^ 0
}
