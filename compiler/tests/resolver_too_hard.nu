// The version search stops (AGORA-1420): N packages that each need one of
// N - 1 slots to themselves have no solution, and every combination has to be
// tried to know it. Six are answered; twelve would take minutes, and the
// index is somebody else's data, so the resolver gives up and says so.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/lockfile.nu`
$ `stdlib/ext/manifest.nu`
$ `stdlib/ext/resolver.nu`

// The index of `p<me>` (version k needs slot `h<k>` at version <me>) or of a
// slot (one version for each package).
@ index_of i packages s name → String {
    : b package == ( nurl_str_get name 0 ) 112
    : String digits ( string_from ( nurl_str_slice name 1 - ( nurl_str_len name ) 1 ) )
    : ~ String t ( string_from `{ "name": "` )
    ( string_push_str t name )
    ( string_push_str t `", "versions": [` )
    : ~ i k 1
    ~ <= k ? package - packages 1 packages {
        ? > k 1 { ( string_push_str t `,` ) } {}
        ( string_push_str t `{ "version": "` ) ( string_push_int t k ) ( string_push_str t `.0.0", "checksum": "c", "deps": [` )
        ? package {
            ( string_push_str t `{ "name": "h` ) ( string_push_int t k ) ( string_push_str t `", "req": "=` )
            ( string_push_str t ( string_data digits ) ) ( string_push_str t `.0.0" }` )
        } {}
        ( string_push_str t `] }` )
        = k + k 1
    }
    ( string_push_str t `] }` )
    ^ t
}

@ try i n → v {
    : ( @ !RegIndex RegistryFetchErr s s ) fetch \ s registry s name → !RegIndex RegistryFetchErr {
        : String text ( index_of n name )
        ^ ( registry_index_decode name text )
    }
    : ( Vec Dep ) roots ( vec_new [Dep] )
    : ~ i k 1
    ~ <= k n {
        : ~ String name ( string_from `p` )
        ( string_push_int name k )
        ( vec_push [Dep] roots @ Dep { name ( string_new ) ( string_from `*` ) ( string_new ) } )
        = k + k 1
    }
    ( nurl_print_int n )
    ( nurl_print `: ` )
    ?? ( resolve_registry roots `https://reg/` fetch ) {
        F e → { ( nurl_println ( string_data ( resolve_err_text e ) ) ) }
        T locked → { ( nurl_println `solved` ) }
    }
}

@ main → i {
    ( try 6 )
    ( try 12 )
    ^ 0
}
