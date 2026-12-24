// view_held_by_a_named_value_put_into_an_lru_cache_kept_past_its_source: agora #1490 — the same by a name, into an LruCache
// Closed: a value a call takes over as well as stores goes into the container with what it holds; the call had taken it before its store was judged, and what it held was no longer found there.
// main c2d72a573: accepted; AddressSanitizer: heap-use-after-free.
// map: §2.10 | A2 | rejected | - | agora #1490: a view in a named value an LruCache took over, its source gone
$ `stdlib/core/string.nu`
$ `stdlib/std/lru.nu`

: V { String own s view }

@ main → i {
    : ( LruCache V ) d ( lru_new [V] 4 )
    { : String t ( string_from `a long string on the heap that dies` ) : V x @ V { ( string_from `o` ) ( string_data t ) } ( lru_put [V] d `k` x ) }
    : s r ?? ( lru_get [V] d `k` ) { T q → . q view F → `-` }
    ( nurl_println r )
    ^ 0
}
