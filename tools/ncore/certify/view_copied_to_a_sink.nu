$ `stdlib/core/string.nu`

// AGORA-1243: a view of a live String handed to a raw-text `sink`
// parameter. nurlc hands the callee a copy of the text (`__nurl_sinkstr`
// with no owner: `nurl_strdup`), read from the view at the call; the
// String stays the caller's and is dropped at its scope's end.

@ keep sink s x → i { ^ ( nurl_str_len x ) }

@ main → i {
    : String t ( string_from `a heap string long enough to be on the heap` )
    : s v ( string_data t )
    ^ ( keep v )
}
