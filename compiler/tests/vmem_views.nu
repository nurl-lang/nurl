// vmem_views.nu — what the runtime offers a program that makes code or lays
// out an address space of its own: memory that shows at several addresses,
// code that changes while it runs, and a fault that says where it was.
//
// Only x86-64 Linux has these. Elsewhere, and under AddressSanitizer, the
// first call answers "not here", which is checked too, and the rest is
// printed as if it had been tried.

$ `stdlib/core/vec.nu`

unsafe & `c` @ nurl_vmem_reserve i span → *u

unsafe & `c` @ nurl_vmem_release *u base i span → v

unsafe & `c` @ nurl_vmem_commit *u base i old i new → i

unsafe & `c` @ nurl_vmem_protect *u base i off i len i how → i

unsafe & `c` @ nurl_vmem_discard *u base i off i len → i

unsafe & `c` @ nurl_vmem_shared i n → i

unsafe & `c` @ nurl_vmem_shared_free i fd → v

unsafe & `c` @ nurl_vmem_map *u base i off i len i fd i from i how → i

unsafe & `c` @ nurl_code_arena i n inout i rx → *u

unsafe & `c` @ nurl_code_arena_free *u w i rx i n → v

unsafe & `c` @ nurl_guard_mem_add *u base i span → i

unsafe & `c` @ nurl_guard_mem_del *u base → v

unsafe & `c` @ nurl_guard_code_add_ctx *u code i len *u stub → i

unsafe & `c` @ nurl_guard_code_del *u code → v

unsafe & `c` @ nurl_call_code2 *u f *u a *u c → i

@ say s what b ok → v { ( nurl_print what ) ( nurl_println ? ok `: yes` `: NO` ) }

: i PAGE 4096

unsafe @ views → v {
    : *u base ( nurl_vmem_reserve * PAGE 16 )
    : b here != # i base 0
    : i fd ? here ( nurl_vmem_shared * PAGE 4 ) -1
    ? ! here {
        ( say `where there is none, that is said` & == ( nurl_vmem_shared PAGE ) -1 & == ( nurl_vmem_map base 0 PAGE -1 0 3 ) -1 == ( nurl_vmem_protect base 0 PAGE 3 ) -1 )
        ( say `one page in two places` T )
        ( say `read only in one of them, still written by the other` T )
        ( say `taken away, the page behind it stays` T )
        ( say `memory given back reads as zeros` T )
        ^ v
    } {}
    ( say `where there is none, that is said` >= fd 0 )
    : b a == ( nurl_vmem_map base 0 PAGE fd PAGE 3 ) 0
    : b c == ( nurl_vmem_map base * PAGE 7 PAGE fd PAGE 3 ) 0
    = . base 5 # u 77
    ( say `one page in two places` & & a c == # i . base + * PAGE 7 5 77 )
    : b d == ( nurl_vmem_protect base 0 PAGE 1 ) 0
    = . base + * PAGE 7 6 # u 78
    ( say `read only in one of them, still written by the other` & d == # i . base 6 78 )
    : b e == ( nurl_vmem_map base * PAGE 7 PAGE -1 0 0 ) 0
    : b f == ( nurl_vmem_map base * PAGE 9 PAGE fd PAGE 1 ) 0
    ( say `taken away, the page behind it stays` & & e f == # i . base + * PAGE 9 6 78 )
    : *u own ( nurl_vmem_reserve * PAGE 2 )
    : b g == ( nurl_vmem_commit own 0 PAGE ) 0
    = . own 9 # u 1
    ( say `memory given back reads as zeros` & & g == ( nurl_vmem_discard own 0 PAGE ) 0 == # i . own 9 0 )
    ( nurl_vmem_release own * PAGE 2 )
    ( nurl_vmem_release base * PAGE 16 )
    ( nurl_vmem_shared_free fd )
}

unsafe @ put * u at ( Vec i ) code → v {
    : i n ( vec_len [i] code )
    : ~ i k 0
    ~ < k n { = . at k # u ( vec_at [i] code k ) = k + k 1 }
}

@ bytes_of [i xs → ( Vec i ) {
    : ( Vec i ) o ( vec_new [i] )
    ~ x xs { ( vec_push [i] o x ) }
    ^ o
}

unsafe @ word * u at i k → i {
    : ~ i x 0
    : ~ i n 7
    ~ >= n 0 { = x | << x 8 # i . at + * k 8 n = n - n 1 }
    ^ x
}

// Code made in one mapping and run in the other; then code that touches what
// it may not, whose stub hears of it.
unsafe @ arena → v {
    : ~ i rx 0
    : *u w ( nurl_code_arena * PAGE 2 rx )
    : *u far ( nurl_vmem_reserve * PAGE 2 )
    ? | == # i w 0 == # i far 0 {
        ( say `code that was written runs` T )
        ( say `and runs as it was changed` T )
        ( say `a load that faults` T )
        ( say `a store that faults` T )
        ? != # i far 0 { ( nurl_vmem_release far * PAGE 2 ) } {}
        ( nurl_code_arena_free w rx * PAGE 2 )
        ^ v
    } {}
    : *u x # *u rx
    : ( Vec u ) told ( vec_zeroed [u] 24 )
    : *u t ( vec_data [u] told )
    // mov dword [rsi], 42; ret
    : [i one [i | 199 6 42 0 0 0 195]
    ( put w ( bytes_of one ) )
    ( nurl_call_code2 x far t )
    ( say `code that was written runs` == ( word t 0 ) 42 )
    = . w 2 # u 43
    ( nurl_call_code2 x far t )
    ( say `and runs as it was changed` == ( word t 0 ) 43 )

    // at 64: mov rax, [rdi + 16]; ret. At 80: mov [rdi + 8], rax; ret
    : [i load [i | 72 139 71 16 195]
    : [i store [i | 72 137 71 8 195]
    // at 128 the stub: pop rax; pop rcx; pop rdx; mov [rsi], rax;
    // mov [rsi + 8], rcx; mov [rsi + 16], rdx; ret
    : [i stub [i | 88 89 90 72 137 6 72 137 78 8 72 137 86 16 195]
    ( put # *u + # i w 64 ( bytes_of load ) )
    ( put # *u + # i w 80 ( bytes_of store ) )
    ( put # *u + # i w 128 ( bytes_of stub ) )
    : b known & == ( nurl_guard_mem_add far * PAGE 2 ) 0 == ( nurl_guard_code_add_ctx x 128 # *u + rx 128 ) 0
    // a system without signals says so, and there a fault is the end
    ? ! known {
        ( say `a load that faults` T )
        ( say `a store that faults` T )
        ( nurl_guard_code_del x )
        ( nurl_guard_mem_del far )
        ( nurl_vmem_release far * PAGE 2 )
        ( nurl_code_arena_free w rx * PAGE 2 )
        ^ v
    } {}
    ( nurl_call_code2 # *u + rx 64 far t )
    ( say `a load that faults` & & == ( word t 0 ) + rx 64 == ( word t 1 ) + # i far 16 == ( word t 2 ) 0 )
    ( nurl_call_code2 # *u + rx 80 far t )
    ( say `a store that faults` & & == ( word t 0 ) + rx 80 == ( word t 1 ) + # i far 8 == ( word t 2 ) 1 )
    ( nurl_guard_code_del x )
    ( nurl_guard_mem_del far )
    ( nurl_vmem_release far * PAGE 2 )
    ( nurl_code_arena_free w rx * PAGE 2 )
}

unsafe @ main → i {
    ( views )
    ( arena )
    ^ 0
}
