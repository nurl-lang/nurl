// Run twice, the closure grows a field beside the one its first run left a view of: that
// view stays good (AGORA-1936).
// map: §2.4 | A2 | runs-clean | - | a second run ends the views of what it changes, not of what is beside it

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ mk i n → String { ^ ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) }

: S { String text ( Vec i ) scratch }

@ twice ( @ v inout S ( Vec s ) ) f inout S x ( Vec s ) o → v { ( f x o ) ( f x o ) }

@ main → i {
    : ~ S x @ S { ( mk 1 ) ( vec_new [i] ) }
    : ( Vec s ) o ( vec_new [s] )
    ( twice \ inout S x ( Vec s ) o → v { ( vec_push [s] o ( string_data . x text ) ) ( vec_push [i] . x scratch 1 ) } x o )
    ?? ( vec_get [s] o 0 ) { T a → { ( nurl_println a ) } F → {} }
    ^ 0
}
