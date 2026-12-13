$ `stdlib/core/string.nu`

// AGORA-1243: a view handed to a raw-text `sink` parameter is copied there
// (`__nurl_sinkstr`), and the copy reads the view. Here the String the view
// was taken of is handed to a sink first: the copy would read freed text.
// nurlc refuses it, and so does the checker (the copy's read of the view).

@ keep sink s x → i { ^ ( nurl_str_len x ) }

@ eat sink String t → i { ^ ( string_len t ) }

@ main → i {
    : String t ( string_from `a heap string long enough to be on the heap` )
    : s v ( string_data t )
    : i n ( eat t )
    ^ + n ( keep v )
}
