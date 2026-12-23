// enum_payload_one_pointer_in_structs.nu — a struct whose only field is a
// one-pointer handle is one pointer as well (a HashMap, a Set, a Deque, a
// program's own struct around a String), and as an enum's payload it lies in
// the slot itself: built, matched, copied, handed on, dropped at the end and
// by a panic. The runtime counts the blocks: the enum adds none. (The
// optimiser may leave out a block nothing reads, so each count is held to a
// limit, not to an exact value.)

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bench.nu`
$ `stdlib/std/deque.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/panic.nu`
$ `stdlib/std/set.nu`

: | Node {
    Leaf i
    Names ( Set i )
    Table ( HashMap i String )
    Queue ( Deque String )
    Both Outer Outer
    Late i Later
}

// (Below the enum that holds them, the inner one last.)
: Later { Deep it }

: Outer { Deep it }

: Deep { String text }

@ hash i x → i { ^ ( hash_int x ) }

@ eq i x i y → b { ^ == x y }

@ deep s text → Deep { ^ @ Deep { ( string_from text ) } }

@ size Node n → i {
    ^ ?? n {
        Leaf k → k
        Names s → ( set_len [i] s )
        Table t → ( map_len [i String] t )
        Queue q → ( deque_len [String] q )
        Both a b → + ( string_len . . a it text ) ( string_len . . b it text )
        Late k l → + k ( string_len . . l it text )
    }
}

@ make i k → Node {
    ? == k 0 { ^ @ Node { Leaf 7 } } {}
    ? == k 1 {
        : ( Set i ) s ( set_new [i] )
        : b _s ( set_add [i] s 4 \ i x → i { ^ ( hash x ) } \ i x i y → b { ^ ( eq x y ) } )
        ^ @ Node { Names s }
    } {}
    ? == k 2 {
        : ( HashMap i String ) m ( map_new [i String] )
        : ?String _m ( map_set [i String] m 1 ( string_from `one` ) \ i x → i { ^ ( hash x ) } \ i x i y → b { ^ ( eq x y ) } )
        ^ @ Node { Table m }
    } {}
    ? == k 3 {
        : ( Deque String ) q ( deque_new [String] )
        ( deque_push_back [String] q ( string_from `a` ) )
        ( deque_push_back [String] q ( string_from `b` ) )
        ^ @ Node { Queue q }
    } {}
    ? == k 4 { ^ @ Node { Both @ Outer { ( deep `left` ) } @ Outer { ( deep `right!` ) } } } {}
    ^ @ Node { Late 100 @ Later { ( deep `later` ) } }
}

@ take sink Node n → String {
    ^ ?? n {
        Both a b → . . b it text
        Late _ l → . . l it text
        _ → ( string_from `-` )
    }
}

@ blocks s what i limit ( @ v ) body → v {
    : i n ( bench_result_allocs_per_op ( bench_run what 100 body ) )
    ( nurl_print what )
    ? <= n limit { ( nurl_println `: ok` ) } {
        ( nurl_print `: ` ) ( nurl_print ( nurl_str_int n ) ) ( nurl_println ` blocks` )
    }
}

@ main → i {
    : ~ i k 0
    ~ < k 6 {
        : Node n ( make k )
        : Node copy ( mem_dup n )
        ( nurl_print ( nurl_str_int ( size n ) ) )
        ( nurl_print `/` )
        ( nurl_print ( nurl_str_int ( size copy ) ) )
        ( nurl_print ` ` )
        : String last ( take copy )
        ( nurl_println ( string_data last ) )
        = k + k 1
    }
    // A panic releases one held by the frame; two others live on in a Vec.
    : ( Vec Node ) kept ( vec_new [Node] )
    ?? ( recover \ → v {
        : Node held ( make 4 )
        ( vec_push [Node] kept ( make 2 ) )
        ( vec_push [Node] kept ( make 5 ) )
        ? > ( size held ) 3 { ( nurl_panic `stop` ) } {}
    } ) { T _ → ( nurl_println `no panic` ) F _ → ( nurl_println `a panic` ) }
    ( nurl_println ( nurl_str_int ( vec_len [Node] kept ) ) )
    ( blocks `an empty map in an enum, 1 block` 1 \ → v { : Node n @ Node { Table ( map_new [i String] ) } } )
    ( blocks `an empty deque in an enum, 1 block` 1 \ → v { : Node n @ Node { Queue ( deque_new [String] ) } } )
    ( blocks `two wrapped texts in an enum, 4 blocks` 4 \ → v {
        : Node n @ Node { Both @ Outer { ( deep `left` ) } @ Outer { ( deep `right` ) } }
    } )
    ^ 0
}
