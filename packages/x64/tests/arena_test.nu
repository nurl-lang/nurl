// tests/arena_test.nu — code in an arena: it runs, it can be changed while it
// is there, a fault comes back with where it was, and offsets outside the
// arena do nothing.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `../src/x64.nu`
$ `../src/arena.nu`

unsafe & `c` @ nurl_vmem_reserve i span → *u

unsafe & `c` @ nurl_vmem_release *u base i span → v

: i SIZE 8192

: i SPAN 65536

: i STUB 1024

// what went wrong is counted here
: Count { ( Vec i ) failed }

@ check Count c s what b ok → v {
    ( vec_put [i] . c failed 0 + ( vec_at [i] . c failed 0 ) 1 )
    ? ok { ^ v } {}
    ( vec_put [i] . c failed 1 + ( vec_at [i] . c failed 1 ) 1 )
    ( nurl_print `FAIL arena: ` )
    ( nurl_println what )
}

// f ( long *out ) { out[0] = x; }
@ says i x → ( Vec u ) {
    : ( Vec u ) o ( vec_new [u] )
    ( x64_mov_ri o RAX x 0 )
    ( x64_st o 1 RDI 0 RAX )
    ( x64_ret o )
    ^ o
}

@ jump → ( Vec u ) {
    : ( Vec u ) o ( vec_new [u] )
    : i _site ( x64_jmp o )
    ^ o
}

// f ( long *out ) touches the memory out[4] points to, 16 bytes in.
@ touches b writing → ( Vec u ) {
    : ( Vec u ) o ( vec_new [u] )
    ( x64_ld o 1 RDX RDI 32 )
    ? writing { ( x64_st o 1 RDX 16 RDX ) } { ( x64_ld o 1 RAX RDX 16 ) }
    ( x64_ret o )
    ^ o
}

// What a fault leads to: out[0] the instruction, out[1] the address, out[2]
// whether it was a write.
@ stub → ( Vec u ) {
    : ( Vec u ) o ( vec_new [u] )
    ( x64_pop o RAX )
    ( x64_pop o RCX )
    ( x64_pop o RDX )
    ( x64_st o 1 RDI 0 RAX )
    ( x64_st o 1 RDI 8 RCX )
    ( x64_st o 1 RDI 16 RDX )
    ( x64_ret o )
    ^ o
}

unsafe @ main → i {
    : Count c @ Count { ( vec_zeroed [i] 2 ) }
    : *u mem ( nurl_vmem_reserve SPAN )
    : Arena a ( arena_new SIZE mem SPAN STUB )
    ? ! ( arena_ok a ) {
        ( nurl_println `arena: there is none on this host` )
        ^ 0
    } {}
    : ( Vec i ) out ( vec_zeroed [i] 8 )
    : *u p # *u ( vec_data [i] out )

    : ( Vec u ) one ( says 1 )
    : ( Vec u ) two ( says 2 )
    : ( Vec u ) way ( jump )
    ( check c `no arena whose stub lies outside it` ! ( arena_ok ( arena_new SIZE # *u + # i mem SPAN SPAN SIZE ) ) )
    ( check c `no code past the end` ! ( arena_write a - SIZE 1 two ) )
    ( check c `code is taken` & & ( arena_write a 0 one ) ( arena_write a 128 two ) ( arena_write a 256 way ) )
    ( arena_run a 0 p 0 )
    ( check c `it runs` == ( vec_at [i] out 0 ) 1 )
    ( arena_turn a 257 0 )
    ( vec_put [i] out 0 0 )
    ( arena_run a 256 p 0 )
    ( check c `a jump leads there` == ( vec_at [i] out 0 ) 1 )
    ( arena_turn a 257 128 )
    ( arena_run a 256 p 0 )
    ( check c `and elsewhere once it is turned` == ( vec_at [i] out 0 ) 2 )
    ( arena_lead a 0 128 )
    ( vec_put [i] out 0 0 )
    ( arena_run a 0 p 0 )
    ( check c `a jump put over code is taken` == ( vec_at [i] out 0 ) 2 )

    : ( Vec u ) load ( touches F )
    : ( Vec u ) store ( touches T )
    : ( Vec u ) back ( stub )
    ( check c `more code` & & ( arena_write a 512 load ) ( arena_write a 640 store ) ( arena_write a STUB back ) )
    ( vec_put [i] out 4 # i mem )
    ( arena_run a 512 p 0 )
    ( check c `a load that faults says which` == ( vec_at [i] out 0 ) + ( arena_code a ) 516 )
    ( check c `what it wanted` == ( vec_at [i] out 1 ) + # i mem 16 )
    ( check c `and that it read` == ( vec_at [i] out 2 ) 0 )
    ( arena_run a 640 p 0 )
    ( check c `a store that faults, too` & == ( vec_at [i] out 0 ) + ( arena_code a ) 644 == ( vec_at [i] out 2 ) 1 )

    // outside
    ( check c `nothing before the arena` ! ( arena_write a -1 one ) )
    ( check c `nothing that goes past its end` ! ( arena_write a - SIZE 1 one ) )
    ( check c `up to its end is inside` ( arena_write a - SIZE ( vec_len [u] one ) one ) )
    ( arena_lead a - SIZE 4 0 )
    ( arena_turn a - SIZE 3 0 )
    ( arena_turn a 257 SIZE )
    ( arena_lead a -1 0 )
    ( vec_put [i] out 0 0 )
    ( arena_run a - SIZE ( vec_len [u] one ) p 0 )
    ( check c `a jump that does not fit is not begun` == ( vec_at [i] out 0 ) 1 )
    ( arena_run a 256 p 0 )
    ( check c `nor one turned to the outside` == ( vec_at [i] out 0 ) 2 )
    ( arena_run a SIZE p 0 )
    ( arena_run a -8 p 0 )
    ( check c `and nothing there is run` == ( vec_at [i] out 0 ) 2 )

    // another one beside it, for no memory
    : Arena b ( arena_new SIZE # *u 0 0 0 )
    ( check c `without memory of its own there is none` ! ( arena_ok b ) )

    : i n ( vec_at [i] . c failed 0 )
    : i bad ( vec_at [i] . c failed 1 )
    ( nurl_println ( nurl_str_cat4 `arena: ` ( nurl_str_int - n bad ) ` of ` ( nurl_str_cat ( nurl_str_int n ) ` checks pass` ) ) )
    ^ ? == bad 0 0 1
}
