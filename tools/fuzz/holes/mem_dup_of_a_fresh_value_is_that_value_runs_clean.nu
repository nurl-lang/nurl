// mem_dup_of_a_fresh_value_is_that_value_runs_clean: `( mem_dup X )`, X a call's result, a join with a call on one arm, a match, a field out of a call's result, another `mem_dup`; the copy bound, assigned, discarded and given to an `inout` parameter
// Closed (agora #1485): what the operand's own bit says is the caller's becomes the copy, on the runs it says so; a lent operand is copied as before. The old value of the `inout` parameter is released, and a copy nobody takes too.
// main e08a59649: LeakSanitizer: the operand leaked, the parameter's old value leaked, the discarded copy leaked.
// map: §7.6 | A2 | runs-clean | - | agora #1485: mem_dup of a value nobody else owns
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/mem.nu`

: P { String t i n }

@ mk i n → String { : String t ( string_from `a text long enough for the heap ` ) ( string_push_int t n ) ^ t }

@ mkp i n → P { ^ @ P { ( mk n ) n } }

@ pick b c String x → String { ? c { ^ x } {} ^ ( mk 9 ) }

@ put inout String o String w b c → v {
    = o ( mem_dup w )
    = o ( mem_dup ( pick c w ) )
    = o ( mem_dup ( mk 3 ) )
}

@ go b c ? i m String w → i {
    : String a ( mem_dup ( mk 1 ) )
    : String d ( mem_dup ? c ( mk 2 ) w )
    : String e ( mem_dup ?? m { T n → ( mk n ) F → w } )
    : String g ( mem_dup . ( mkp 4 ) t )
    : String h ( mem_dup ( mem_dup ( pick c w ) ) )
    : ~ String k ( mk 5 )
    = k ( mem_dup ( pick c w ) )
    ( mem_dup w )
    ? c { ( mem_dup ( mk 6 ) ) } { ( put k w c ) }
    ^ + + + + + ( string_len a ) ( string_len d ) ( string_len e ) ( string_len g ) ( string_len h ) ( string_len k )
}

@ main → i {
    : String w ( mk 7 )
    : i n + ( go T @ ?i { T 8 } w ) ( go F @ ?i { F } w )
    ? != n * 12 ( string_len w ) { ( nurl_eprintln `probe check failed: a copy is not the value it copies` ) ^ 1 } {}
    ^ 0
}
