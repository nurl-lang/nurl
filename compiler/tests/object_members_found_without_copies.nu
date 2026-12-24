// object_members_found_without_copies.nu — a member of a JSON object is found,
// replaced and added at a cost that does not depend on how many there are:
// a lookup allocates nothing, setting a member that is there nothing but the
// value given, and building an object of twice the members twice the blocks,
// a buffer grown or two aside.

$ `stdlib/core/string.nu`
$ `stdlib/std/bench.nu`
$ `stdlib/ext/json.nu`

@ name i k → String { ^ ( string_from ( nurl_str_cat `member-` ( nurl_str_int k ) ) ) }

@ built i n → Json {
    : Json o ( json_obj_new )
    : ~ i k 0
    ~ < k n {
        : String m ( name k )
        : b _set ( json_obj_set o ( string_data m ) ( json_int k ) )
        = k + k 1
    }
    ^ o
}

@ per_op ( @ v ) body → i { ^ ( bench_result_allocs_per_op ( bench_run `` 64 body ) ) }

@ say s what i n → v { ( nurl_print what ) ( nurl_print `: ` ) ( nurl_println_int n ) }

@ of_size i n → v {
    : Json o ( built n )
    : String last ( name - n 1 )
    ( say `members` n )
    ( say `  get, blocks` ( per_op \ → v { ?? ( json_obj_get o ( string_data last ) ) { T v → { ? != ( json_as_int v ) - n 1 { ( nurl_panic `wrong member` ) } {} } F _ → { ( nurl_panic `no member` ) } } } ) )
    ( say `  has not, blocks` ( per_op \ → v { ? ( json_obj_has o `no such member` ) { ( nurl_panic `a member too many` ) } {} } ) )
    ( say `  set again, blocks` ( per_op \ → v { : b _new ( json_obj_set o ( string_data last ) ( json_int - n 1 ) ) } ) )
    : i once ( per_op \ → v { : Json _o ( built n ) } )
    : i twice ( per_op \ → v { : Json _o ( built * 2 n ) } )
    ( nurl_print `  twice the members, twice the blocks: ` )
    ( nurl_println ? <= twice + * 2 once 4 `yes` `no` )
}

@ main → i {
    ( of_size 5 )
    ( of_size 500 )
    ^ 0
}
