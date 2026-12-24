// tests/check.nu — what the tests of the machine as a library share.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/ext/env.nu`
$ `../src/run.nu`

: Tally { ( Vec i ) n }

@ check Tally t s what b ok → v {
    ( vec_put [i] . t n 0 + ( vec_at [i] . t n 0 ) 1 )
    ? ok { ^ v } {}
    ( vec_put [i] . t n 1 + ( vec_at [i] . t n 1 ) 1 )
    ( nurl_println ( nurl_str_cat `FAIL ` what ) )
}

@ eq Tally t s what i got i want → v {
    ? == got want { ( check t what T ) ^ v } {}
    ( check t ( nurl_str_cat4 what `: got ` ( nurl_str_int got ) ( nurl_str_cat `, want ` ( nurl_str_int want ) ) ) F )
}

// a number from the environment, or the usual one
@ setting s name i usual → i {
    ^ ?? ( env_get name ) { T x → ?? ( string_to_int x ) { T k → k F _ → usual } F _ → usual }
}

: i CODE 65536
: i DATA 131072

// a machine with one page of code and one of data, pc at the code
@ small ( Vec i ) prog i code_prot → Machine {
    : Machine m ( fresh 24 64 )
    ( mem_map m CODE 8192 code_prot )
    ( mem_map m DATA 4096 | PG_R PG_W )
    ( put_words m CODE prog )
    ( reg_pc_set m CODE )
    ^ m
}

@ put_words Machine m i va ( Vec i ) words → v {
    : ( Vec u ) raw ( vec_new [u] )
    ~ w words { ( bytes_push_u32_le raw # u32 w ) }
    ( mem_write m va ( slice_from_vec [u] raw ) T )
}

@ vec4 i a i c i d i e → ( Vec i ) {
    : ( Vec i ) o ( vec_new [i] )
    ( vec_push [i] o a ) ( vec_push [i] o c ) ( vec_push [i] o d ) ( vec_push [i] o e )
    ^ o
}

@ RX → i { ^ | PG_R PG_X }

@ RWX → i { ^ | | PG_R PG_W PG_X }

@ trap_is Tally t s what Machine m i cause i tval i pc → v {
    ( eq t ( nurl_str_cat what ` cause` ) ( trap_cause m ) cause )
    ( eq t ( nurl_str_cat what ` value` ) ( trap_value m ) tval )
    ( eq t ( nurl_str_cat what ` pc` ) ( reg_pc m ) pc )
}

// A machine of the kind under test: RV_JIT=1 in the environment asks for one
// that runs generated code from the first instruction.
@ fresh i bits i pages → Machine {
    : Machine m ( machine_new bits pages )
    ? ( env_is_set `RV_JIT` ) { ( machine_jit m ) ( jit_eager m 1 ) } {}
    ^ m
}

@ env_is_set s name → b { ^ ?? ( env_get name ) { T _ → T F _ → F } }

// Say how many checks passed; the exit status.
@ verdict Tally t s who → i {
    : i n ( vec_at [i] . t n 0 )
    : i bad ( vec_at [i] . t n 1 )
    ( nurl_println ( nurl_str_cat4 who `: ` ( nurl_str_int - n bad ) ( nurl_str_cat3 ` of ` ( nurl_str_int n ) ` checks pass` ) ) )
    ^ ? > bad 0 1 0
}
