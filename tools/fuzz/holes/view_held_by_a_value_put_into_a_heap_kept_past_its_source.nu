// view_held_by_a_value_put_into_a_heap_kept_past_its_source: agora #1490 — the same into a Heap
// Closed: a value a call takes over as well as stores goes into the container with what it holds; the call had taken it before its store was judged, and what it held was no longer found there.
// main c2d72a573: accepted; AddressSanitizer: heap-use-after-free.
// map: §2.10 | A2 | rejected | - | agora #1490: a view in a value a Heap took over, its source gone
$ `stdlib/core/string.nu`
$ `stdlib/std/heap.nu`

: V { String own s view }

@ main → i {
    : ( Heap V ) d ( heap_new [V] )
    { : String t ( string_from `a long string on the heap that dies` ) ( heap_push [V] d @ V { ( string_from `o` ) ( string_data t ) } \ V a V b → i { ^ - ( string_len . a own ) ( string_len . b own ) } ) }
    : s r ?? ( heap_peek [V] d ) { T q → . q view F → `-` }
    ( nurl_println r )
    ^ 0
}
