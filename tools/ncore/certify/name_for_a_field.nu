// AGORA-2252: a name for an owner's field is a borrow of it: read, looped over,
// matched, and grown through, of a parameter, a local, and a Vec's element.
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: Block { ( Vec String ) lines i n }

: Entry { ?String title ( Vec i ) marks }

@ mk → Block {
    : ( Vec String ) l ( vec_new [String] )
    ( vec_push [String] l ( string_from `ab` ) )
    ^ @ Block { l 1 }
}

@ width Block b → i {
    : ( Vec String ) l . b lines
    : ~ i n 0
    ~ x l { = n + n ( string_len x ) }
    ^ n
}

@ add Block b → v {
    : ( Vec String ) l . b lines
    ( vec_push [String] l ( string_from `cde` ) )
}

@ total ( Vec Block ) v → i {
    : ~ i n 0
    : ~ i k 0
    ~ < k ( vec_len [Block] v ) {
        : ( Vec String ) l . ( vec_at [Block] v k ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] l ) { = n + n ( string_len ( vec_at [String] l j ) ) = j + j 1 }
        = k + k 1
    }
    ^ n
}

@ title_len Entry e → i {
    : ?String o . e title
    ^ ?? o { T t → ( string_len t ) F → 0 }
}

@ main → i {
    : Block b ( mk )
    ( add b )
    : i w ( width b )
    : ( Vec Block ) v ( vec_new [Block] )
    ( vec_push [Block] v b )
    ( vec_push [Block] v ( mk ) )
    : i t ( title_len @ Entry { @ ?String { T ( string_from `abcd` ) } ( vec_new [i] ) } )
    ^ - + + w ( total v ) t 16
}
