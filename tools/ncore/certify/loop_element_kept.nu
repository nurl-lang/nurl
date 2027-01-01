// AGORA-2259: the element a `~` loop lends, given to an owner: pushed into
// another Vec, by its own name or a second one, or put into a literal. The Vec
// it lies in keeps its own, and the owner is given a copy.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/arc.nu`

: | Value { Nil Number i Text String }

: Row { String name i n }

: Table { ( Vec Row ) rows i n }

@ copied ( Vec Value ) v → ( Vec Value ) {
    : ( Vec Value ) out ( vec_new [Value] )
    ~ x v { ( vec_push [Value] out x ) }
    ^ out
}

@ add inout Table t ( Vec Row ) v → v {
    ~ x v { ( vec_push [Row] . t rows x ) }
}

@ rows_of ( Vec String ) names → ( Vec Row ) {
    : ( Vec Row ) out ( vec_new [Row] )
    ~ x names { : String name x ( vec_push [Row] out @ Row { name 1 } ) }
    ^ out
}

@ some ( Vec ( Vec String ) ) v → i {
    : ( Vec ? String ) out ( vec_new [? String] )
    ~ inner v { ~ x inner { ( vec_push [? String] out @ ?String { T x } ) } }
    ^ ( vec_len [? String] out )
}

@ shares ( Vec ( Arc String ) ) v → i {
    : ( Vec ( Arc String ) ) out ( vec_new [( Arc String )] )
    ~ x v { ( vec_push [( Arc String )] out x ) }
    ^ ( vec_len [( Arc String )] out )
}

@ main → i {
    : ( Vec Value ) a ( vec_new [Value] )
    ( vec_push [Value] a @ Value { Text ( string_from `a` ) } )
    : ( Vec Value ) b ( copied a )
    : ( Vec String ) names ( vec_new [String] )
    ( vec_push [String] names ( string_from `b` ) )
    : ( Vec Row ) rows ( rows_of names )
    : ~ Table t @ Table { ( vec_new [Row] ) 0 }
    ( add t rows )
    : ( Vec ( Vec String ) ) all ( vec_new [( Vec String )] )
    ( vec_push [( Vec String )] all names )
    : ( Vec ( Arc String ) ) hs ( vec_new [( Arc String )] )
    ( vec_push [( Arc String )] hs ( arc_new [String] ( string_from `c` ) ) )
    : i n + ( vec_len [Value] a ) + ( vec_len [Value] b ) ( vec_len [Row] . t rows )
    ^ ? == 5 + n + ( some all ) ( shares hs ) 0 1
}
