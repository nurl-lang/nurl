// fail_open_shapes: AGORA-1067. One function per shape that phase D's
// extractor must not certify once its LLVM is edited: selftest.sh makes the
// edits (a field handed on untracked, a clone removed under the trivial
// shortcut, a flag cleared before a closure call, a type's drops all
// deleted, a simd tier's release doubled). Unedited, the program certifies.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Pair { String a i n }
: Box1 { String t }
: Box2 { String t String u }
: Nest { Pair p i k }

@ pass sink String s → i { ^ ( string_len s ) }

@ d1 → i {
    : Pair p @ Pair { ( string_from `a heap string the pair owns, long enough` ) 1 }
    ^ ( pass . p a )
}

@ take sink Pair p → i { ^ . p n }

@ put inout Box2 b sink String s → v { = . b t s }

@ d6 → i {
    : Pair p @ Pair { ( string_from `a heap string the pair owns, long enough` ) 1 }
    ^ ( take @ Pair { ( string_clone . p a ) 2 } )
}

@ take2 sink Box2 b → i { ^ ( string_len . b u ) }

@ d8 → i {
    : Pair p @ Pair { ( string_from `a heap string the pair owns, long enough` ) 1 }
    ^ ( take2 @ Box2 { ( string_clone . p a ) ( string_from `a fresh string for the second field, long enough` ) } )
}

@ takenest sink Nest x → i { ^ . x k }

@ d9 i n → i {
    : String s ( string_from `a heap string moved on one branch, long enough` )
    ? > n 2 { ^ ( take @ Pair { s 1 } ) } {}
    ^ + ( string_len s ) ( takenest @ Nest { @ Pair { ( string_from `inner, long enough for the heap` ) 1 } 2 } )
}

@ d7 → i {
    : ~ Box2 b @ Box2 { ( string_from `the first field, long enough for the heap` ) ( string_from `the second field, long enough for the heap` ) }
    ( put b ( string_from `a third string the call stores, long enough` ) )
    ^ ( string_len . b t )
}

@ cp String s → String { ^ ( string_clone s ) }

@ d3 i n → i {
    : String s ( string_from `a heap string the frame releases, long enough` )
    : ( @ i String ) c \ String x → i { ^ ( string_len x ) }
    ? > n 2 { ^ ( pass s ) } {}
    ^ ( c s )
}

@ d4 → i {
    : Box1 b @ Box1 { ( string_from `a heap string in a struct, long enough` ) }
    ^ ( string_len . b t )
}

simd @ d5 i n → i {
    : ~ ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v n )
    ^ ( vec_len [i] v )
}

@ main → i {
    : String s ( string_from `the caller's heap string, long enough for sure` )
    : String t ( cp s )
    ^ + + + + + + + + ( d1 ) ( d6 ) ( d7 ) ( d8 ) ( d9 1 ) ( d3 1 ) ( d4 ) ( d5 3 ) ( string_len t )
}
