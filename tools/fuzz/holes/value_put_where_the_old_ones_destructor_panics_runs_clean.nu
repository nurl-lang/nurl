// value_put_where_the_old_ones_destructor_panics_runs_clean: a binding, a field, an element or an `inout` place given a new value where the `% Drop` of the old one, or of what the old closure captured, panics.
// Guard for AGORA-1905: what was in hand then was released by nobody.
// map: §7.2 | A2 | runs-clean | - | a new closure is on the journal, or in its place, while the old one is released: a destructor that panics releases each once
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/panic.nu`

: ~ i g_made 0
: ~ i g_gone 0

: H { i n String t }

% Drop H { @ drop H h → v { = g_gone + g_gone 1 } }

: HP { i n String t }

// (The destructor of the value numbered 1 panics.)
% Drop HP { @ drop HP h → v { = g_gone + g_gone 1 ? == . h n 1 { ( nurl_panic `in the destructor` ) } {} } }

@ mk i n → String { ^ ( string_from `a text long enough for the heap` ) }

@ mh i n → H { = g_made + g_made 1 ^ @ H { n ( mk n ) } }

@ mp i n → HP { = g_made + g_made 1 ^ @ HP { n ( mk n ) } }

// Runs k; every value made is released once when it is over, panic or not.
@ run ( @ i ) k s what → v {
    : ~ i r 0
    ?? ( recover \ → v { = r ( k ) } ) { T u → {} F e → {} }
    ? != g_made g_gone { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) } {}
    = g_made 0
    = g_gone 0
}

@ copy HP h → String { ^ ( string_from ( string_data . h t ) ) }

@ cph HP h → H { ^ ( mh 7 ) }

@ cpo HP h → ?String { ^ @ ?String { T ( mk 2 ) } }

@ cpc HP h → ( @ i ) { : String t ( mk 1 ) ^ \ → i { ^ ( string_len t ) } }

@ cps HP h → s { ^ ( nurl_str_cat ( string_data . h t ) `y` ) }

@ cpv HP h → ( Vec String ) { : ( Vec String ) v ( vec_new [String] ) ( vec_push [String] v ( mk 3 ) ) ^ v }

@ lendt HP h → String { ^ . h t }

@ two HP a HP b → String { ^ ( mk 1 ) }

@ num HP h → i { ^ . h n }

@ any HP h b c → String { ^ ? c . h t ( mk 3 ) }

@ st String s → i { ^ ( string_len s ) }

% Say { @ say HP h → String }

% Say HP { @ say HP h → String { ^ ( mk 4 ) } }

: W { ( @ i ) f i n }

@ mw HP h → W { : String t ( mk 1 ) ^ @ W { \ → i { ^ ( string_len t ) } 1 } }

@ oh i n → ?HP { ^ @ ?HP { T ( mp n ) } }

@ rh i n → !HP i { ^ @ !HP i { T ( mp n ) } }

: BX { HP h String s }

@ mb i n → BX { ^ @ BX { ( mp n ) ( mk 3 ) } }

: | EE { EA HP EB }

@ me i n → EE { ^ @ EE { EA ( mp n ) } }

@ cap i n → ( @ i ) { : HP h ( mp n ) ^ \ → i { ^ . h n } }

: FH { ( @ i ) f i n }

@ g_9a b c → i { : String s ?? ( oh 1 ) { T h → ( copy h ) F → ( mk 2 ) } ^ ( string_len s ) }

@ g_9b b c → i { : ~ HP h ( mp 1 ) = h ( mp 2 ) ^ . h n }

@ g_9c b c → i { : ~ BX b ( mb 3 ) = . b h ( mp 1 ) = . b h ( mp 2 ) ^ . . b h n }

@ g_9d b c → i { : ~ BX b ( mb 1 ) = b ( mb 2 ) ^ . . b h n }

@ g_9e b c → i { : ( Vec HP ) v ( vec_new [HP] ) ( vec_push [HP] v ( mp 1 ) ) ( vec_set [HP] v 0 ( mp 2 ) ) ^ 1 }

@ g_9f b c → i { : String s . ( mb 1 ) s ^ ( string_len s ) }

@ g_9g b c → i { : ~ ? HP o ( oh 1 ) = o ( oh 2 ) ^ 1 }

@ g_9h b c → i { : ~ ? HP o ( oh 1 ) = o @ ?HP { F } ^ 1 }

@ g_9i b c → i { : i n ?? ( oh 1 ) { T h → . h n F → 2 } ^ n }

@ g_9j b c → i { : String s ?? ( me 1 ) { EA h → ( copy h ) EB → ( mk 2 ) } ^ ( string_len s ) }

@ g_9k b c → i { : HP q ?? ( rh 1 ) { T h → ( mp + 1 . h n ) F e → ( mp 3 ) } ^ . q n }

@ g_9l b c → i { : ( Vec HP ) v ( vec_new [HP] ) ( vec_push [HP] v ( mp 1 ) ) ( vec_clear [HP] v ) ^ 1 }

@ g_9m b c → i { : ( Vec HP ) v ( vec_new [HP] ) ( vec_push [HP] v ( mp 1 ) ) ( vec_push [HP] v ( mp 2 ) ) : ?HP q ( vec_pop [HP] v ) ^ 1 }

@ g_9n b c → i { ( mp 1 ) ^ 1 }

@ g_9o b c → i { : HP h ( mp 1 ) ^ ( string_len ( copy h ) ) }

@ g_9p b c → i { : ~ HP h ( mp 1 ) : HP j ( mp 3 ) = h j ^ . h n }

@ g_9q b c → i { : HP a ( mp 1 ) : String s ( copy a ) : HP b2 ( mp 4 ) ^ ( string_len s ) }

@ g_9s b c → i { : ~ ( @ i ) f ( cap 1 ) = f ( cap 2 ) ^ ( f ) }

@ g_9t b c → i { : ~ i i2 0 ~ < i2 3 { : HP h ( mp - 2 i2 ) = i2 + i2 1 } ^ 1 }

@ g_9u b c → i { : ~ HP h ( mp 1 ) = h ? c ( mp 2 ) ( mp 3 ) ^ . h n }

@ g_9v b c → i { : ~ BX b ( mb 1 ) = . b s ( copy . b h ) = b @ BX { ( mp 5 ) ( copy . b h ) } ^ 1 }

@ g_aa b c → i { : ~ ( @ i ) f ( cap 1 ) = f ( cap 2 ) ^ ( f ) }

@ g_ab b c → i { : ~ ( @ i ) f ( cap 1 ) = f \ → i { ^ 3 } ^ ( f ) }

@ g_ac b c → i { : ~ ( @ i ) f ( cap 1 ) : String t ( mk 3 ) = f \ → i { ^ ( string_len t ) } ^ ( f ) }

@ g_ad b c → i { : ~ ( @ i ) f ( cap 1 ) : ( @ i ) q ( cap 3 ) = f q ^ ( f ) }

@ g_ae b c → i { : ~ ( @ i ) f ( cap 1 ) ( re_ae f ) ^ ( f ) }

@ re_ae inout ( @ i ) x → v { = x ( cap 2 ) }

@ g_af b c → i { : ~ FH b @ FH { ( cap 1 ) 2 } = . b f ( cap 2 ) ^ . b n }

@ g_ag b c → i { : ~ FH b @ FH { ( cap 1 ) 2 } = b @ FH { ( cap 2 ) 3 } ^ . b n }

@ g_ah b c → i { : ~ ( @ i ) f ( cap 1 ) = f ? c ( cap 2 ) ( cap 3 ) ^ ( f ) }

@ g_ai b c → i { : ~ ( @ i ) f ( cap 1 ) ? c { = f ( cap 2 ) } {} ^ ( f ) }

@ g_aj b c → i { : ~ ( @ i ) f ( cap 1 ) : ( @ v ) g2 \ → v { = f ( cap 2 ) } ( g2 ) ^ ( f ) }

@ g_ak b c → i { : ~ ( @ i ) f ( cap 1 ) = f { : ( @ i ) q ( cap 2 ) q } ^ ( f ) }

@ g_al b c → i { : ( Vec ( @ i ) ) v ( vec_new [( @ i )] ) ( vec_push [( @ i )] v ( cap 1 ) ) ( vec_set [( @ i )] v 0 ( cap 2 ) ) ^ 1 }

@ g_am b c → i { : ~ ( @ i ) f ( cap 2 ) = f ( cap 3 ) ^ ( f ) }

@ g_an b c → i { : ~ ( @ i ) f \ → i { ^ 3 } ~ == ( f ) 3 { = f ( cap 1 ) } = f ( cap 2 ) ^ ( f ) }

@ g_ba b c → i { : ~ ( @ i ) f ( cap 3 ) ( re_ba f ) ^ ( f ) }

@ re_ba inout ( @ i ) x → v { = x ( cap 2 ) ( nurl_panic `p` ) }

@ g_bb b c → i { : ~ ( @ i ) f ( cap 3 ) ( re_bb f ) ^ ( f ) }

@ re_bb inout ( @ i ) x → v { = x ( cap 2 ) = x ( cap 4 ) ( nurl_panic `p` ) }

@ g_bc b c → i { : ~ ( @ i ) f ( cap 3 ) ( re_bc f ) ^ ( f ) }

@ re_bc inout ( @ i ) x → v { = x ( cap 2 ) }

@ g_bd b c → i { : ~ ( @ i ) f ( cap 3 ) ( re_bd f ) ^ ( f ) }

@ re_bd inout ( @ i ) x → v { ? == ( x ) 3 { = x ( cap 2 ) } {} : HP z ( mp 1 ) }

@ g_be b c → i { : ~ FH f @ FH { ( cap 3 ) 1 } ( re_be f ) ^ . f n }

@ re_be inout FH x → v { = . x f ( cap 2 ) ( nurl_panic `p` ) }

@ g_bf b c → i { : ~ FH f @ FH { ( cap 1 ) 1 } ( re_bf f ) ^ . f n }

@ re_bf inout FH x → v { = . x f ( cap 2 ) }

@ g_bg b c → i { : ~ HP f ( mp 1 ) ( re_bg f ) ^ . f n }

@ re_bg inout HP x → v { = x ( mp 2 ) }

@ g_bh b c → i { : ~ HP f ( mp 3 ) ( re_bh f ) ^ . f n }

@ re_bh inout HP x → v { = x ( mp 2 ) ( nurl_panic `p` ) }

@ g_bi b c → i { : ~ ( @ i ) f ( cap 3 ) ( re_bi f ) ^ ( f ) }

@ re_bi inout ( @ i ) x → v { ( r2_bi x ) ( nurl_panic `p` ) }

@ r2_bi inout ( @ i ) x → v { = x ( cap 2 ) }

@ g_bj b c → i { : ~ ( @ i ) f ( cap 3 ) : ( @ v ) k \ → v { = f ( cap 2 ) ( nurl_panic `p` ) } ( k ) ^ ( f ) }

@ g_bk b c → i { : ~ ( @ i ) f ( cap 3 ) : ~ i j 0 ~ < j 3 { ( re_bk f j ) = j + j 1 } ^ ( f ) }

@ re_bk inout ( @ i ) x i j → v { = x ( cap + j 5 ) ? == j 1 { ( nurl_panic `p` ) } {} }

@ g_bl b c → i { : ~ ( @ i ) f \ → i { ^ 8 } ( re_bl f ) ^ ( f ) }

@ re_bl inout ( @ i ) x → v { = x ( cap 2 ) ( nurl_panic `p` ) }

@ main → i {
    ( run \ → i { ^ ( g_9a T ) } `9a` )
    ( run \ → i { ^ ( g_9b T ) } `9b` )
    ( run \ → i { ^ ( g_9c T ) } `9c` )
    ( run \ → i { ^ ( g_9d T ) } `9d` )
    ( run \ → i { ^ ( g_9e T ) } `9e` )
    ( run \ → i { ^ ( g_9f T ) } `9f` )
    ( run \ → i { ^ ( g_9g T ) } `9g` )
    ( run \ → i { ^ ( g_9h T ) } `9h` )
    ( run \ → i { ^ ( g_9i T ) } `9i` )
    ( run \ → i { ^ ( g_9j T ) } `9j` )
    ( run \ → i { ^ ( g_9k T ) } `9k` )
    ( run \ → i { ^ ( g_9l T ) } `9l` )
    ( run \ → i { ^ ( g_9m T ) } `9m` )
    ( run \ → i { ^ ( g_9n T ) } `9n` )
    ( run \ → i { ^ ( g_9o T ) } `9o` )
    ( run \ → i { ^ ( g_9p T ) } `9p` )
    ( run \ → i { ^ ( g_9q T ) } `9q` )
    ( run \ → i { ^ ( g_9s T ) } `9s` )
    ( run \ → i { ^ ( g_9t T ) } `9t` )
    ( run \ → i { ^ ( g_9u T ) } `9u` )
    ( run \ → i { ^ ( g_9v T ) } `9v` )
    ( run \ → i { ^ ( g_aa T ) } `aa` )
    ( run \ → i { ^ ( g_ab T ) } `ab` )
    ( run \ → i { ^ ( g_ac T ) } `ac` )
    ( run \ → i { ^ ( g_ad T ) } `ad` )
    ( run \ → i { ^ ( g_ae T ) } `ae` )
    ( run \ → i { ^ ( g_af T ) } `af` )
    ( run \ → i { ^ ( g_ag T ) } `ag` )
    ( run \ → i { ^ ( g_ah T ) } `ah` )
    ( run \ → i { ^ ( g_ai T ) } `ai` )
    ( run \ → i { ^ ( g_aj T ) } `aj` )
    ( run \ → i { ^ ( g_ak T ) } `ak` )
    ( run \ → i { ^ ( g_al T ) } `al` )
    ( run \ → i { ^ ( g_am T ) } `am` )
    ( run \ → i { ^ ( g_an T ) } `an` )
    ( run \ → i { ^ ( g_ba T ) } `ba` )
    ( run \ → i { ^ ( g_bb T ) } `bb` )
    ( run \ → i { ^ ( g_bc T ) } `bc` )
    ( run \ → i { ^ ( g_bd T ) } `bd` )
    ( run \ → i { ^ ( g_be T ) } `be` )
    ( run \ → i { ^ ( g_bf T ) } `bf` )
    ( run \ → i { ^ ( g_bg T ) } `bg` )
    ( run \ → i { ^ ( g_bh T ) } `bh` )
    ( run \ → i { ^ ( g_bi T ) } `bi` )
    ( run \ → i { ^ ( g_bj T ) } `bj` )
    ( run \ → i { ^ ( g_bk T ) } `bk` )
    ( run \ → i { ^ ( g_bl T ) } `bl` )
    ^ 0
}
