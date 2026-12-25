// mem_dup_of_a_value_of_its_own_takes_it_runs_clean: `( mem_dup ( mk ) )`: what a call, a join or a block made is the copy
// main ec5b67431: the operand leaked.
// map: §7.6 | A2 | runs-clean | - | AGORA-1837: the operand of `mem_dup` where it is a value of its own
$ `stdlib/core/string.nu`

: B { String s i k }

@ mk → String { ^ ( string_from `a text long enough for the heap` ) }

@ mkb → B { ^ @ B { ( mk ) 3 } }

@ pick b c String x String y → String { ? c { ^ x } {} ^ y }

@ id String x → String { ^ x }

@ run b c → i {
    : String a ( mk )
    : String b ( mem_dup ( mk ) )
    : String d ( mem_dup ( pick c ( mk ) a ) )
    : String e ( mem_dup ? c ( mk ) a )
    : String f ( mem_dup { : i k 1 ( mk ) } )
    : String g ( mem_dup { ( id a ) } )
    : B h ( mem_dup @ B { a 1 } )
    ^ + + + + + + ( string_len a ) ( string_len b ) ( string_len d ) ( string_len e ) ( string_len f ) ( string_len g ) ( string_len . h s )
}

@ main → i { ( nurl_println_int + ( run T ) ( run F ) ) ^ 0 }
