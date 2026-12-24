// views_held_by_values_put_into_library_containers_runs_clean: a struct that holds a view is put into a BTree, an OrdMap, an LruCache and a Heap, by a literal and by a name; what it views outlives each of them.
// Guard for agora #1490: the container holds the view, and that refuses nothing where the source lives on.
// main c2d72a573: accepted and clean; refused where the source ends first since agora #1490.
// map: §2.10 | A2 | runs-clean | - | agora #1490 guard: a view in a value a library container took over, its source living on
$ `stdlib/core/string.nu`
$ `stdlib/std/btree.nu`
$ `stdlib/std/heap.nu`
$ `stdlib/std/lru.nu`
$ `stdlib/std/ordmap.nu`

: V { String own s view }

@ mk String t → V { ^ @ V { ( string_from `owned` ) ( string_data t ) } }

@ main → i {
    : String t ( string_from `a long string on the heap that lives` )
    : ( BTree i V ) b ( btree_new [i V] )
    ( btree_set [i V] b 1 @ V { ( string_from `o` ) ( string_data t ) } \ i a i c → i { ^ - a c } )
    : V x ( mk t )
    ( btree_set [i V] b 2 x \ i a i c → i { ^ - a c } )
    ( nurl_println ?? ( btree_get [i V] b 2 \ i a i c → i { ^ - a c } ) { T q → . q view F → `-` } )
    : ( OrdMap i V ) o ( ordmap_new [i V] )
    ( ordmap_set [i V] o 1 @ V { ( string_from `o` ) ( string_data t ) } \ i a i c → i { ^ - a c } )
    ( nurl_println ?? ( ordmap_get [i V] o 1 \ i a i c → i { ^ - a c } ) { T q → . q view F → `-` } )
    : ( LruCache V ) l ( lru_new [V] 1 )
    ( lru_put [V] l `k` ( mk t ) )
    ( lru_put [V] l `n` ( mk t ) )
    ( nurl_println ?? ( lru_get [V] l `n` ) { T q → . q view F → `-` } )
    : ( Heap V ) h ( heap_new [V] )
    ( heap_push [V] h ( mk t ) \ V a V c → i { ^ - ( string_len . a own ) ( string_len . c own ) } )
    ( nurl_println ?? ( heap_peek [V] h ) { T q → . q view F → `-` } )
    ^ 0
}
