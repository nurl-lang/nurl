// literal_over_a_parameter_returned_out_of_a_join_runs_clean: a struct literal over a parameter with no copy, returned out of an arm of a `?` or a `??`, or out of a block, `^ ? c @ C { p 1 } @ C { q 1 }`, beside arms that make their value, lend another parameter or leave another way.
// Guard for AGORA-1861: the literal took the parameter over while the function answered that it lends it: a leak of a temporary, and beside an arm that lends, a use after free of the caller's value.
// map: §7.6 | A2 | runs-clean | - | a literal in an arm of a returned join is its own return: each call answers whether its result is lent, and each value is released once
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i g_made 0
: ~ i g_gone 0

: H { i n String t }

// (A panic in this one would hide the rest: it only counts.)
% Drop H { @ drop H h → v { = g_gone + g_gone 1 } }

: B { String k i z }

: C { H k i z }

@ mk i n → String { ^ ( string_from `a text long enough for the heap` ) }

@ mh i n → H { = g_made + g_made 1 ^ @ H { n ( mk n ) } }

@ mo i n → ?H { ^ @ ?H { T ( mh n ) } }

@ eo sink ? H x → i { ^ ?? x { T q → . q n F → 0 } }

@ eh sink H x → i { ^ . x n }

// Every value made is released once by now.
@ even s what → v {
    ? != g_made g_gone { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) } {}
    = g_made 0
    = g_gone 0
}

@ f_w2 b c H p H q → C { : C z @ C { p 1 } ^ z }

@ g_w2 b c → i { : C b1 ( f_w2 c ( mh 1 ) ( mh 2 ) ) ^ . . b1 k n }

@ f_w8 b c H p H q → C { ^ ? c @ C { p 1 } @ C { ( mh 5 ) 1 } }

@ g_w8 b c → i { : C b1 ( f_w8 c ( mh 1 ) ( mh 2 ) ) ^ . . b1 k n }

@ f_w9 b c H p H q → C { ^ ? c @ C { p 1 } @ C { q 1 } }

@ g_w9 b c → i { : H x ( mh 1 ) : H y ( mh 2 ) : C b1 ( f_w9 c x y ) ^ . . b1 k n }

@ f_wa b c H p H q → C { ^ ? c @ C { p 1 } @ C { ( mh 5 ) 1 } }

@ g_wa b c → i { : H x ( mh 1 ) : H y ( mh 2 ) : C b1 ( f_wa c x y ) ^ . . b1 k n }

@ f_wb b c H p H q → C { @ C { p 1 } }

@ g_wb b c → i { : C b1 ( f_wb c ( mh 1 ) ( mh 2 ) ) ^ . . b1 k n }

@ f_wc b c H p H q → C { ^ @ C { p 1 } }

@ g_wc b c → i { : C b1 ( f_wc c ( mh 1 ) ( mh 2 ) ) ^ . . b1 k n }

@ f_wd b c H p H q → C { ^ @ C { p 1 } }

@ g_wd b c → i { : H x ( mh 1 ) : H y ( mh 2 ) : C b1 ( f_wd c x y ) ^ . . b1 k n }

@ f_we b c H p H q → C { ? c { ^ @ C { p 1 } } {} ^ @ C { ( mh 5 ) 1 } }

@ g_we b c → i { : C b1 ( f_we c ( mh 1 ) ( mh 2 ) ) ^ . . b1 k n }

@ f_wf b c H p H q → C { ? c { ^ @ C { p 1 } } {} ^ @ C { ( mh 5 ) 1 } }

@ g_wf b c → i { : H x ( mh 1 ) : H y ( mh 2 ) : C b1 ( f_wf c x y ) ^ . . b1 k n }

@ f_wg b c sink H p sink H q → C { ^ ? c @ C { p 1 } @ C { q 1 } }

@ g_wg b c → i { : C b1 ( f_wg c ( mh 1 ) ( mh 2 ) ) ^ . . b1 k n }

@ f_wk b c H p H q → C { ^ @ C { p 1 } }

@ g_wk b c → i { ^ . . ( f_wk c ( mh 1 ) ( mh 2 ) ) k n }

@ f_xa b c H p H q → C { ^ ? c @ C { p 1 } @ C { p 2 } }

@ g_xa b c → i { : C b1 ( f_xa c ( mh 1 ) ( mh 2 ) ) ^ . . b1 k n }

@ f_xb b c H p H q → C { ^ ? c @ C { p 1 } @ C { p 2 } }

@ g_xb b c → i { : H x ( mh 1 ) : H y ( mh 2 ) : C b1 ( f_xb c x y ) ^ . . b1 k n }

@ f_xd b c H p C z → C { ^ ? c @ C { p 1 } z }

@ g_xd b c → i { : H x ( mh 1 ) : C y @ C { ( mh 2 ) 3 } : C b1 ( f_xd c x y ) ^ . . b1 k n }

@ f_xf b c H p H q → C { ? < . p n 0 { ^ @ C { ( mh 7 ) 1 } } {} ^ ? c @ C { p 1 } @ C { q 1 } }

@ g_xf b c → i { : H x ( mh 1 ) : H y ( mh 2 ) : C b1 ( f_xf c x y ) ^ . . b1 k n }

@ f_xj b c H p H q → C { ^ ? c ? > . p n 0 @ C { p 1 } @ C { ( mh 5 ) 1 } @ C { q 1 } }

@ g_xj b c → i { : H x ( mh 1 ) : H y ( mh 2 ) : C b1 ( f_xj c x y ) ^ . . b1 k n }

@ f_xl b c H p H q → C { ^ ? c @ C { p 1 } ( k_xl q ) }

@ k_xl H q → C { ^ @ C { ( mh + 1 . q n ) 1 } }

@ g_xl b c → i { : C b1 ( f_xl c ( mh 1 ) ( mh 2 ) ) ^ . . b1 k n }

@ f_xn b c H p H q → C { ^ ? c @ C { p 1 } ( k_xn q ) }

@ k_xn H q → C { ^ @ C { q 1 } }

@ g_xn b c → i { : H x ( mh 1 ) : H y ( mh 2 ) : C b1 ( f_xn c x y ) ^ . . b1 k n }

@ f_0a b c H p H q → C { ? c { ^ @ C { p 1 } } {} ^ ( k_0a q ) }

@ k_0a H q → C { ^ @ C { ( mh + 1 . q n ) 1 } }

@ g_0a b c → i { : C b1 ( f_0a c ( mh 1 ) ( mh 2 ) ) ^ . . b1 k n }

@ k_0b H q → C { ^ @ C { ( mh + 1 . q n ) 1 } }

@ f_0b b c H p H q → C { ? c { ^ @ C { p 1 } } {} ^ ( k_0b q ) }

@ g_0b b c → i { : C b1 ( f_0b c ( mh 1 ) ( mh 2 ) ) ^ . . b1 k n }

@ k_0c H q → C { ^ @ C { ( mh + 1 . q n ) 1 } }

@ f_0c b c H p H q → C { ? c { ^ @ C { p 1 } } {} ^ @ C { ( mh + 1 . q n ) 1 } }

@ g_0c b c → i { : C b1 ( f_0c c ( mh 1 ) ( mh 2 ) ) ^ . . b1 k n }

@ k_0d H q → C { ^ @ C { ( mh + 1 . q n ) 1 } }

@ f_0d b c H p H q → C { ? c { ^ @ C { p 1 } } {} ^ ( k_0d q ) }

@ g_0d b c → i { : H x ( mh 1 ) : H y ( mh 2 ) : C b1 ( f_0d c x y ) ^ . . b1 k n }

@ k_0e H q → C { ^ @ C { ( mh + 1 . q n ) 1 } }

@ f_0e b c H p i q → C { ? c { ^ @ C { p 1 } } {} ^ @ C { ( mh q ) 1 } }

@ g_0e b c → i { : C b1 ( f_0e c ( mh 1 ) 2 ) ^ . . b1 k n }

@ k_0f H q → C { ^ @ C { ( mh + 1 . q n ) 1 } }

@ kk_0f i q → C { ^ @ C { ( mh q ) 1 } }

@ f_0f b c H p i q → C { ? c { ^ @ C { p 1 } } {} ^ ( kk_0f q ) }

@ g_0f b c → i { : C b1 ( f_0f c ( mh 1 ) 2 ) ^ . . b1 k n }

@ kk_0g i q → H { ^ ( mh q ) }

@ f_0g b c H p i q → H { ? c { ^ p } {} ^ ( kk_0g q ) }

@ g_0g b c → i { : H b1 ( f_0g c ( mh 1 ) 2 ) ^ . b1 n }

@ kk_0h i q → H { ^ ( mh q ) }

@ f_0h b c H p i q → H { ^ ? c p ( kk_0h q ) }

@ g_0h b c → i { : H b1 ( f_0h c ( mh 1 ) 2 ) ^ . b1 n }

@ kk_0i H q → H { ^ ( mh . q n ) }

@ f_0i b c H p H q → H { ^ ? c p ( kk_0i q ) }

@ g_0i b c → i { : H b1 ( f_0i c ( mh 1 ) ( mh 2 ) ) ^ . b1 n }

@ kk_0j H q → H { ^ ( mh . q n ) }

@ f_0j b c H p H q → H { ? c { ^ p } {} ^ ( kk_0j q ) }

@ g_0j b c → i { : H b1 ( f_0j c ( mh 1 ) ( mh 2 ) ) ^ . b1 n }

@ kk_0k H q → H { ^ ( mh . q n ) }

@ f_0k b c H p H q → C { ? c { ^ @ C { p 1 } } {} ^ @ C { ( kk_0k q ) 1 } }

@ g_0k b c → i { : C b1 ( f_0k c ( mh 1 ) ( mh 2 ) ) ^ . . b1 k n }

@ f_1f b c H p H q → C { ^ { : i z 3 ? c @ C { p z } @ C { q 1 } } }

@ g_1f b c → i { : H x ( mh 1 ) : H y ( mh 2 ) : C b1 ( f_1f c x y ) ^ . . b1 k n }

@ f_1g b c H p H q → C { ^ { : i z 3 ? c { : i y 3 { @ C { p y } } } @ C { q 1 } } }

@ g_1g b c → i { : H x ( mh 1 ) : H y ( mh 2 ) : C b1 ( f_1g c x y ) ^ . . b1 k n }

@ f_1h b c H p H q → C { : ~ i k 0 ; { = k + k 1 } ^ ? c @ C { p 1 } @ C { q 1 } }

@ g_1h b c → i { : H x ( mh 1 ) : H y ( mh 2 ) : C b1 ( f_1h c x y ) ^ . . b1 k n }

@ f_1i b c H p H q → C { : H z ( mh 8 ) ^ ? c @ C { p 1 } @ C { z 1 } }

@ g_1i b c → i { : H x ( mh 1 ) : H y ( mh 2 ) : C b1 ( f_1i c x y ) ^ . . b1 k n }

@ f_1j b c H p H q → C { : H z ( mh 8 ) ^ ? c @ C { p 1 } { : H zz ( mh 6 ) @ C { zz . z n } } }

@ g_1j b c → i { : H x ( mh 1 ) : H y ( mh 2 ) : C b1 ( f_1j c x y ) ^ . . b1 k n }

@ f_1k b c H p H q → C { : ( @ C b ) k \ b d → C { ^ ? d @ C { ( mh 5 ) 1 } @ C { ( mh 6 ) 1 } } ^ ( k c ) }

@ g_1k b c → i { : H x ( mh 1 ) : H y ( mh 2 ) : C b1 ( f_1k c x y ) ^ . . b1 k n }

: | E1L { One H Two }

@ f_1l b c H p H q → E1L { ^ ? c @ E1L { One p } @ E1L { Two } }

@ g_1l b c → i { : H x ( mh 1 ) : H y ( mh 2 ) : E1L b1 ( f_1l c x y ) ^ ?? b1 { One w → . w n Two → 9 } }

@ f_c3 b c H p H q → C { ^ ? c @ C { p 1 } @ C { q 1 } }

@ g_c3 b c → i { : H p ( mh 1 ) : H q ( mh 2 ) : C b1 ( f_c3 c p q ) ^ . . b1 k n }

@ f_c4 b c H p → C { ^ ? c @ C { p 1 } @ C { ( mh 5 ) 1 } }

@ g_c4 b c → i { : C b1 ( f_c4 c ( mh 1 ) ) ^ . . b1 k n }

@ main → i {
    ( nurl_println_int + ( g_w2 T ) ( g_w2 F ) )
    ( even `w2` )
    ( nurl_println_int + ( g_w8 T ) ( g_w8 F ) )
    ( even `w8` )
    ( nurl_println_int + ( g_w9 T ) ( g_w9 F ) )
    ( even `w9` )
    ( nurl_println_int + ( g_wa T ) ( g_wa F ) )
    ( even `wa` )
    ( nurl_println_int + ( g_wb T ) ( g_wb F ) )
    ( even `wb` )
    ( nurl_println_int + ( g_wc T ) ( g_wc F ) )
    ( even `wc` )
    ( nurl_println_int + ( g_wd T ) ( g_wd F ) )
    ( even `wd` )
    ( nurl_println_int + ( g_we T ) ( g_we F ) )
    ( even `we` )
    ( nurl_println_int + ( g_wf T ) ( g_wf F ) )
    ( even `wf` )
    ( nurl_println_int + ( g_wg T ) ( g_wg F ) )
    ( even `wg` )
    ( nurl_println_int + ( g_wk T ) ( g_wk F ) )
    ( even `wk` )
    ( nurl_println_int + ( g_xa T ) ( g_xa F ) )
    ( even `xa` )
    ( nurl_println_int + ( g_xb T ) ( g_xb F ) )
    ( even `xb` )
    ( nurl_println_int + ( g_xd T ) ( g_xd F ) )
    ( even `xd` )
    ( nurl_println_int + ( g_xf T ) ( g_xf F ) )
    ( even `xf` )
    ( nurl_println_int + ( g_xj T ) ( g_xj F ) )
    ( even `xj` )
    ( nurl_println_int + ( g_xl T ) ( g_xl F ) )
    ( even `xl` )
    ( nurl_println_int + ( g_xn T ) ( g_xn F ) )
    ( even `xn` )
    ( nurl_println_int + ( g_0a T ) ( g_0a F ) )
    ( even `0a` )
    ( nurl_println_int + ( g_0b T ) ( g_0b F ) )
    ( even `0b` )
    ( nurl_println_int + ( g_0c T ) ( g_0c F ) )
    ( even `0c` )
    ( nurl_println_int + ( g_0d T ) ( g_0d F ) )
    ( even `0d` )
    ( nurl_println_int + ( g_0e T ) ( g_0e F ) )
    ( even `0e` )
    ( nurl_println_int + ( g_0f T ) ( g_0f F ) )
    ( even `0f` )
    ( nurl_println_int + ( g_0g T ) ( g_0g F ) )
    ( even `0g` )
    ( nurl_println_int + ( g_0h T ) ( g_0h F ) )
    ( even `0h` )
    ( nurl_println_int + ( g_0i T ) ( g_0i F ) )
    ( even `0i` )
    ( nurl_println_int + ( g_0j T ) ( g_0j F ) )
    ( even `0j` )
    ( nurl_println_int + ( g_0k T ) ( g_0k F ) )
    ( even `0k` )
    ( nurl_println_int + ( g_1f T ) ( g_1f F ) )
    ( even `1f` )
    ( nurl_println_int + ( g_1g T ) ( g_1g F ) )
    ( even `1g` )
    ( nurl_println_int + ( g_1h T ) ( g_1h F ) )
    ( even `1h` )
    ( nurl_println_int + ( g_1i T ) ( g_1i F ) )
    ( even `1i` )
    ( nurl_println_int + ( g_1j T ) ( g_1j F ) )
    ( even `1j` )
    ( nurl_println_int + ( g_1k T ) ( g_1k F ) )
    ( even `1k` )
    ( nurl_println_int + ( g_1l T ) ( g_1l F ) )
    ( even `1l` )
    ( nurl_println_int + ( g_c3 T ) ( g_c3 F ) )
    ( even `c3` )
    ( nurl_println_int + ( g_c4 T ) ( g_c4 F ) )
    ( even `c4` )
    ^ 0
}
