// shadowing_owner_dies_at_block_end: an inner binding shadows an outer one of the same name; a borrow of the inner one outlives its block.
// The outer binding gets a copy (docs/MEMORY.md §2.2).
// map: exitScope | A1 | runs-clean | h91 | borrow of shadowing inner Vec's element given to an outer binding, copied in
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

@ main → i {
    : ( Vec String ) xs ( vec_new [String] )
    ( vec_push [String] xs ( string_from `outer element string on the heap` ) )
    : String keep ( string_from `keep` )
    : ~ String e keep
    ? > ( nurl_str_len `ab` ) 1 {
        : ( Vec String ) xs ( vec_new [String] )
        ( vec_push [String] xs ( string_from `inner element string on the heap` ) )
        ?? ( vec_get [String] xs 0 ) { T x → { = e x } F → {} }
    } {}
    ( nurl_println_int ( string_len e ) )
    ^ 0
}
