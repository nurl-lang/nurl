// map_iter_releases_the_values_twice_runs_clean: map_iter hands out the map's own values, released by the Pair and by the map
// map: §2.11 | A2 | runs-clean | - | guard: AGORA-2270: map_iter hands out the map's own values, released by the Pair and by the map
$ `stdlib/std/hashmap.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/pair.nu`

@ main → i {
    : ( HashMap i String ) c ( map_new [i String] )
    : ?String q ( map_set [i String] c 1 ( string_from `hello hello hello hello hello` ) \ i k → i { ^ ( hash_int k ) } \ i a i b → b { ^ == a b } )
    : ( @ ?( Pair i String ) i ) d ( map_iter [i String] c )
    ?? ( d 0 ) { T p → {} F → {} }
    ?? ( map_get [i String] c 1 \ i k → i { ^ ( hash_int k ) } \ i a i b → b { ^ == a b } ) { T x → ( nurl_println ( string_data x ) ) F → {} }
    ^ 0
}
