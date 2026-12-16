$ `stdlib/core/string.nu`

// AGORA-1296 step 2: a numeric function whose body binds two literals and
// reads both lengths; each literal's sweep frees only its own block
// (F.sweepL_view_alloc, the store's blocks split by F.BlkSplit).
@ twolit i n → i {
    : s a `hello`
    : s c `hi`
    ^ + n + ( nurl_str_len a ) ( nurl_str_len c )
}

@ main → i { ^ ( twolit 1 ) }
