// diag_call_named_moved_after.nu — a value named for a `sink` parameter is gone
// after the call, as one given by position is (AGORA-1928).
$ `stdlib/core/string.nu`

@ tk sink String x String y → i { ^ + ( string_len x ) ( string_len y ) }

@ main → i {
    : String a ( string_from `aa` )
    : i r ( tk x : a y : ( string_from `b` ) )
    ^ + r ( string_len a )
}
