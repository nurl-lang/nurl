// clo_returned_frees_a_copy_of_its_capture: AGORA-1054. A closure returned
// where it is made frees its capture: `string_free` is a declared `sink`,
// which nurlc hands a copy, and the environment keeps the capture for the
// next call. A2's term: a copy loop into a fresh `Vec`, freed.
$ `stdlib/core/string.nu`

@ cap → ( @ v ) {
    : String x ( string_from `a String local long enough for the heap` )
    ^ \ → v { ( string_free x ) }
}

@ main → i {
    : ( @ v ) c ( cap )
    ( c )
    ( c )
    ^ 0
}
