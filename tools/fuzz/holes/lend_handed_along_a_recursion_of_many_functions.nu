// lend_handed_along_a_recursion_of_many_functions: 68 functions in one recursion each hand back what the one before lends; the summaries were iterated 64 rounds at most, a round took the lend one function on, and the last one's result passed for a value of its own.
// Closed: the summaries are iterated until none changes (nurlc's eng_check_module, check.py's check_program; AGORA-1448).
// Valgrind: invalid read in the block realloc freed (main).
// map: §2.10 | A2 | rejected | - | AGORA-1448: a lend handed back along a recursion of 68 functions, read after its owner grew
$ `stdlib/core/string.nu`

: V { s p }

@ f0 String a i d → V { ? > d 0 { : V w ( f1 a - d 1 ) } {} ^ @ V { ( string_data a ) } }

@ f1 String a i d → V { ? > d 0 { : V w ( f2 a - d 1 ) } {} ^ ( f0 a d ) }

@ f2 String a i d → V { ? > d 0 { : V w ( f3 a - d 1 ) } {} ^ ( f1 a d ) }

@ f3 String a i d → V { ? > d 0 { : V w ( f4 a - d 1 ) } {} ^ ( f2 a d ) }

@ f4 String a i d → V { ? > d 0 { : V w ( f5 a - d 1 ) } {} ^ ( f3 a d ) }

@ f5 String a i d → V { ? > d 0 { : V w ( f6 a - d 1 ) } {} ^ ( f4 a d ) }

@ f6 String a i d → V { ? > d 0 { : V w ( f7 a - d 1 ) } {} ^ ( f5 a d ) }

@ f7 String a i d → V { ? > d 0 { : V w ( f8 a - d 1 ) } {} ^ ( f6 a d ) }

@ f8 String a i d → V { ? > d 0 { : V w ( f9 a - d 1 ) } {} ^ ( f7 a d ) }

@ f9 String a i d → V { ? > d 0 { : V w ( f10 a - d 1 ) } {} ^ ( f8 a d ) }

@ f10 String a i d → V { ? > d 0 { : V w ( f11 a - d 1 ) } {} ^ ( f9 a d ) }

@ f11 String a i d → V { ? > d 0 { : V w ( f12 a - d 1 ) } {} ^ ( f10 a d ) }

@ f12 String a i d → V { ? > d 0 { : V w ( f13 a - d 1 ) } {} ^ ( f11 a d ) }

@ f13 String a i d → V { ? > d 0 { : V w ( f14 a - d 1 ) } {} ^ ( f12 a d ) }

@ f14 String a i d → V { ? > d 0 { : V w ( f15 a - d 1 ) } {} ^ ( f13 a d ) }

@ f15 String a i d → V { ? > d 0 { : V w ( f16 a - d 1 ) } {} ^ ( f14 a d ) }

@ f16 String a i d → V { ? > d 0 { : V w ( f17 a - d 1 ) } {} ^ ( f15 a d ) }

@ f17 String a i d → V { ? > d 0 { : V w ( f18 a - d 1 ) } {} ^ ( f16 a d ) }

@ f18 String a i d → V { ? > d 0 { : V w ( f19 a - d 1 ) } {} ^ ( f17 a d ) }

@ f19 String a i d → V { ? > d 0 { : V w ( f20 a - d 1 ) } {} ^ ( f18 a d ) }

@ f20 String a i d → V { ? > d 0 { : V w ( f21 a - d 1 ) } {} ^ ( f19 a d ) }

@ f21 String a i d → V { ? > d 0 { : V w ( f22 a - d 1 ) } {} ^ ( f20 a d ) }

@ f22 String a i d → V { ? > d 0 { : V w ( f23 a - d 1 ) } {} ^ ( f21 a d ) }

@ f23 String a i d → V { ? > d 0 { : V w ( f24 a - d 1 ) } {} ^ ( f22 a d ) }

@ f24 String a i d → V { ? > d 0 { : V w ( f25 a - d 1 ) } {} ^ ( f23 a d ) }

@ f25 String a i d → V { ? > d 0 { : V w ( f26 a - d 1 ) } {} ^ ( f24 a d ) }

@ f26 String a i d → V { ? > d 0 { : V w ( f27 a - d 1 ) } {} ^ ( f25 a d ) }

@ f27 String a i d → V { ? > d 0 { : V w ( f28 a - d 1 ) } {} ^ ( f26 a d ) }

@ f28 String a i d → V { ? > d 0 { : V w ( f29 a - d 1 ) } {} ^ ( f27 a d ) }

@ f29 String a i d → V { ? > d 0 { : V w ( f30 a - d 1 ) } {} ^ ( f28 a d ) }

@ f30 String a i d → V { ? > d 0 { : V w ( f31 a - d 1 ) } {} ^ ( f29 a d ) }

@ f31 String a i d → V { ? > d 0 { : V w ( f32 a - d 1 ) } {} ^ ( f30 a d ) }

@ f32 String a i d → V { ? > d 0 { : V w ( f33 a - d 1 ) } {} ^ ( f31 a d ) }

@ f33 String a i d → V { ? > d 0 { : V w ( f34 a - d 1 ) } {} ^ ( f32 a d ) }

@ f34 String a i d → V { ? > d 0 { : V w ( f35 a - d 1 ) } {} ^ ( f33 a d ) }

@ f35 String a i d → V { ? > d 0 { : V w ( f36 a - d 1 ) } {} ^ ( f34 a d ) }

@ f36 String a i d → V { ? > d 0 { : V w ( f37 a - d 1 ) } {} ^ ( f35 a d ) }

@ f37 String a i d → V { ? > d 0 { : V w ( f38 a - d 1 ) } {} ^ ( f36 a d ) }

@ f38 String a i d → V { ? > d 0 { : V w ( f39 a - d 1 ) } {} ^ ( f37 a d ) }

@ f39 String a i d → V { ? > d 0 { : V w ( f40 a - d 1 ) } {} ^ ( f38 a d ) }

@ f40 String a i d → V { ? > d 0 { : V w ( f41 a - d 1 ) } {} ^ ( f39 a d ) }

@ f41 String a i d → V { ? > d 0 { : V w ( f42 a - d 1 ) } {} ^ ( f40 a d ) }

@ f42 String a i d → V { ? > d 0 { : V w ( f43 a - d 1 ) } {} ^ ( f41 a d ) }

@ f43 String a i d → V { ? > d 0 { : V w ( f44 a - d 1 ) } {} ^ ( f42 a d ) }

@ f44 String a i d → V { ? > d 0 { : V w ( f45 a - d 1 ) } {} ^ ( f43 a d ) }

@ f45 String a i d → V { ? > d 0 { : V w ( f46 a - d 1 ) } {} ^ ( f44 a d ) }

@ f46 String a i d → V { ? > d 0 { : V w ( f47 a - d 1 ) } {} ^ ( f45 a d ) }

@ f47 String a i d → V { ? > d 0 { : V w ( f48 a - d 1 ) } {} ^ ( f46 a d ) }

@ f48 String a i d → V { ? > d 0 { : V w ( f49 a - d 1 ) } {} ^ ( f47 a d ) }

@ f49 String a i d → V { ? > d 0 { : V w ( f50 a - d 1 ) } {} ^ ( f48 a d ) }

@ f50 String a i d → V { ? > d 0 { : V w ( f51 a - d 1 ) } {} ^ ( f49 a d ) }

@ f51 String a i d → V { ? > d 0 { : V w ( f52 a - d 1 ) } {} ^ ( f50 a d ) }

@ f52 String a i d → V { ? > d 0 { : V w ( f53 a - d 1 ) } {} ^ ( f51 a d ) }

@ f53 String a i d → V { ? > d 0 { : V w ( f54 a - d 1 ) } {} ^ ( f52 a d ) }

@ f54 String a i d → V { ? > d 0 { : V w ( f55 a - d 1 ) } {} ^ ( f53 a d ) }

@ f55 String a i d → V { ? > d 0 { : V w ( f56 a - d 1 ) } {} ^ ( f54 a d ) }

@ f56 String a i d → V { ? > d 0 { : V w ( f57 a - d 1 ) } {} ^ ( f55 a d ) }

@ f57 String a i d → V { ? > d 0 { : V w ( f58 a - d 1 ) } {} ^ ( f56 a d ) }

@ f58 String a i d → V { ? > d 0 { : V w ( f59 a - d 1 ) } {} ^ ( f57 a d ) }

@ f59 String a i d → V { ? > d 0 { : V w ( f60 a - d 1 ) } {} ^ ( f58 a d ) }

@ f60 String a i d → V { ? > d 0 { : V w ( f61 a - d 1 ) } {} ^ ( f59 a d ) }

@ f61 String a i d → V { ? > d 0 { : V w ( f62 a - d 1 ) } {} ^ ( f60 a d ) }

@ f62 String a i d → V { ? > d 0 { : V w ( f63 a - d 1 ) } {} ^ ( f61 a d ) }

@ f63 String a i d → V { ? > d 0 { : V w ( f64 a - d 1 ) } {} ^ ( f62 a d ) }

@ f64 String a i d → V { ? > d 0 { : V w ( f65 a - d 1 ) } {} ^ ( f63 a d ) }

@ f65 String a i d → V { ? > d 0 { : V w ( f66 a - d 1 ) } {} ^ ( f64 a d ) }

@ f66 String a i d → V { ? > d 0 { : V w ( f67 a - d 1 ) } {} ^ ( f65 a d ) }

@ f67 String a i d → V { ^ ( f66 a d ) }

@ main → i {
    : ~ String x ( string_from `first text that lives on the heap` )
    : V v ( f67 x 0 )
    ( string_push_str x `a push that makes the text move to a larger block, so that the old one is freed: xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx` )
    ( nurl_print . v p )
    ^ 0
}
