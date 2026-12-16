$ `stdlib/core/string.nu`

// AGORA-1296 step 3: a numeric function whose body binds a literal, copies
// its binding (a second view of the same static text) and reads the copy's
// length. The copy's sweep, and the literal's, free only the literal's own
// block (F.sweepL_view_alloc, the store's blocks split by F.BlkSplit).

@ alit i n → i {
    : s a `hello`
    : s b a
    ^ + n ( nurl_str_len b )
}

@ main → i {
    ^ ( alit 1 )
}
