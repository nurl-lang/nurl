// value_with_no_copy_joined_and_handed_back_in_an_option_runs_clean: `: ~ Box v ( mk )  = v ? c a a  ^ @ ?Box { T v }`, Box a struct around a value with a destructor and no copy: no key tells whose value v holds, and the option was marked for a copy that such a type does not have. a released what the option held.
// A struct around such a value and one that holds a number alone, by a name `=` gave the join, by the join's own name, out of two locals. Each destructor is counted against the values made.
// map: §7.6 | A2 | runs-clean | - | AGORA-1843: what cannot be copied is handed over, never marked for a copy
$ `stdlib/core/string.nu`

: E { String t i n }

: Box { E e i k }

: Num { i n }

: ~ i g_made 0
: ~ i g_gone 0

% Drop E { @ drop E x → v { = g_gone + g_gone . x n } }

% Drop Num { @ drop Num x → v { = g_gone + g_gone . x n } }

@ box i n → Box {
    = g_made + g_made n
    ^ @ Box { @ E { ( string_from `a text long enough for the heap` ) n } 1 }
}

@ num i n → Num {
    = g_made + g_made n
    ^ @ Num { n }
}

@ size ? Box x → i { ^ ?? x { T b → ( string_len . . b e t ) F → 0 } }

@ number ? Num x → i { ^ ?? x { T m → . m n F → 0 } }

@ box_by_an_assigned_name b c → ?Box {
    : ~ Box a ( box 1 )
    : ~ Box v ( box 9 )
    = v ? c a a
    ^ @ ?Box { T v }
}

@ box_by_the_joins_name b c → ?Box {
    : Box a ( box 1 )
    : Box v ? c a ( box 2 )
    ^ @ ?Box { T v }
}

@ num_by_an_assigned_name b c → ?Num {
    : ~ Num a ( num 1 )
    : ~ Num v ( num 9 )
    = v ? c a a
    ^ @ ?Num { T v }
}

@ num_of_two_locals b c → ?Num {
    : Num a ( num 1 )
    : Num o ( num 2 )
    : Num v ? c a o
    ^ @ ?Num { T v }
}

@ all b c → i {
    : ?Box x ( box_by_an_assigned_name c )
    : ?Box y ( box_by_the_joins_name c )
    : ?Num z ( num_by_an_assigned_name c )
    : ?Num u ( num_of_two_locals c )
    ^ + + ( size x ) ( size y ) + ( number z ) ( number u )
}

@ main → i {
    ( nurl_println_int ( all T ) )
    ( nurl_println_int ( all F ) )
    ( nurl_println_int - g_made g_gone )
    ^ - g_made g_gone
}
