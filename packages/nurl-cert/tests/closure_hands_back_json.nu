// (AGORA-1644) A closure that hands back a function's `Json`: the copy that
// nurlc writes there for a type that may hold views (`__nurl_ret_copy_v`) is
// made only on runs where the function lent its answer, and it never does.
$ `stdlib/ext/json.nu`

@ answer i n → Json { ^ ( json_int n ) }

@ run ( @ Json i ) f i n → b {
    : Json j ( f n )
    ^ ( json_is_null j )
}

@ main → i { ^ ? ( run \ i k → Json { ^ ( answer k ) } 4 ) 1 0 }
