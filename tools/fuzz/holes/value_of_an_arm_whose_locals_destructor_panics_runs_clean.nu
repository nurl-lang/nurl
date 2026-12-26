// value_of_an_arm_whose_locals_destructor_panics_runs_clean: a value that leaves an arm of a `?` or a `??`, or a block, whose local has a `% Drop` that panics where the arm ends: the join has not received it yet.
// Guard for AGORA-1905: what was in hand then was released by nobody.
// map: §7.2 | A2 | runs-clean | - | an arm's value is on the journal while the arm's locals and closures are released: a destructor of one that panics releases it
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

@ mkc HP h2 → ( @ i ) { : HP h ( mp + . h2 n 10 ) ^ \ → i { ^ . h n } }

@ cap i n → ( @ i ) { : HP h ( mp n ) ^ \ → i { ^ . h n } }

@ g_6a b c → i { : String s { : HP h ( mp 1 ) ( copy h ) } ^ ( string_len s ) }

@ g_6b b c → i { : String s ? c { : HP h ( mp 1 ) ( copy h ) } ( mk 2 ) ^ ( string_len s ) }

@ g_6d b c → i { ^ ?? ( cpo ( mp 1 ) ) { T q → ( string_len q ) F → 0 } }

@ g_6e b c → i { : String s ?? ( cpo ( mp 2 ) ) { T q → { : HP h ( mp 1 ) ( copy h ) } F → ( mk 1 ) } ^ ( string_len s ) }

@ g_6f b c → i { ^ ( st { : HP h ( mp 1 ) ( copy h ) } ) }

@ g_6g b c → i { ( copy ( mp 1 ) ) ^ 1 }

@ g_6h b c → i { : ( Vec HP ) v ( vec_new [HP] ) ( vec_push [HP] v ( mp 2 ) ) ( vec_push [HP] v ( mp 1 ) ) : String s ( lv_6h v ) ^ ( string_len s ) }

@ lv_6h ( Vec HP ) v → String { ^ ( mk ( vec_len [HP] v ) ) }

@ g_6i b c → i { : String s ( cv_6i ( mkv_6i 0 ) ) ^ ( string_len s ) }

@ mkv_6i i k → ( Vec HP ) { : ( Vec HP ) v ( vec_new [HP] ) ( vec_push [HP] v ( mp 2 ) ) ( vec_push [HP] v ( mp 1 ) ) ( vec_push [HP] v ( mp 3 ) ) ^ v }

@ cv_6i ( Vec HP ) v → String { ^ ( mk ( vec_len [HP] v ) ) }

@ g_6j b c → i { : !String i s ( rs_6j ( mp 1 ) ) ^ 1 }

@ rs_6j HP h → !String i { ^ @ !String i { T ( mk 1 ) } }

@ g_6k b c → i { ?? ( g2_6k c ) { T x → { ^ x } F e → { ^ e } } }

@ rs_6k HP h → !String i { ^ @ !String i { T ( mk 1 ) } }

@ g2_6k b c → !i i { : String s \ ( rs_6k ( mp 1 ) ) ^ @ !i i { T ( string_len s ) } }

@ g_6l b c → i { : String s ( copy ( id2_6l ( mp 1 ) ) ) ^ ( string_len s ) }

@ id2_6l HP h → HP { ^ h }

@ g_6m b c → i { : HP q ( id2_6m ( mp 1 ) ) ^ . q n }

@ id2_6m HP h → HP { ^ h }

@ g_6n b c → i { : HP q ( id2_6n ( mp 2 ) ( mp 1 ) ) ^ . q n }

@ id2_6n HP h HP j → HP { ^ h }

@ g_6o b c → i { : HP q ( id2_6o ( mp 1 ) ( mp 2 ) ) ^ . q n }

@ id2_6o sink HP h HP j → HP { ^ j }

@ g_6q b c → i { : String s . ( t2_6q ( mp 1 ) ) b ^ ( string_len s ) }

: TT6Q { HP a String b }

@ t2_6q HP h → TT6Q { ^ @ TT6Q { ( mp 2 ) ( mk 1 ) } }

@ g_6r b c → i { : String s . ( t2_6r ( mp 2 ) ) b ^ ( string_len s ) }

: TT6R { HP a String b }

@ t2_6r HP h → TT6R { ^ @ TT6R { ( mp 1 ) ( mk 1 ) } }

@ g_6s b c → i { : E26S e ( em_6s ( mp 1 ) ) ^ 1 }

: | E26S { Ex String Ey }

@ em_6s HP h → E26S { ^ @ E26S { Ex ( mk 1 ) } }

@ g_6t b c → i { : String s ( string_from ( cps ( mp 1 ) ) ) ^ ( string_len s ) }

@ g_7a b c → i { : H s ? c { : HP h ( mp 1 ) ( cph h ) } ( mh 2 ) ^ . s n }

@ g_7b b c → i { : ?String s ? c { : HP h ( mp 1 ) ( cpo h ) } ( cpo ( mp 3 ) ) ^ 1 }

@ g_7c b c → i { : ( @ i ) s ? c { : HP h ( mp 1 ) ( cpc h ) } \ → i { ^ 2 } ^ ( s ) }

@ g_7d b c → i { : s z ? c { : HP h ( mp 1 ) ( cps h ) } `abc` ^ ( nurl_str_len z ) }

@ g_7e b c → i { : ( Vec String ) z ? c { : HP h ( mp 1 ) ( cpv h ) } ( vec_new [String] ) ^ ( vec_len [String] z ) }

@ g_7f b c → i { : String s ? c { : HP h ( mp 1 ) : String q ( copy h ) q } ( mk 2 ) ^ ( string_len s ) }

@ g_7g b c → i { : String o ( mk 2 ) : String s ? c { : HP h ( mp 1 ) ( copy h ) } o ^ ( string_len s ) }

@ g_7h b c → i { : String o ( mk 2 ) : String s ? ! c ( mk 3 ) { : HP h ( mp 1 ) ( copy h ) } ^ ( string_len s ) }

@ g_7i b c → i { ^ ? c { : HP h ( mp 1 ) ( string_len ( copy h ) ) } 0 }

@ g_7j b c → i { ? c { : HP h ( mp 1 ) ( copy h ) } ( mk 2 ) ^ 1 }

@ g_7k b c → i { ^ ( st ? c { : HP h ( mp 1 ) ( copy h ) } ( mk 2 ) ) }

@ g_7l b c → i { : String s ? c { : HP h ( mp 1 ) ? ! c ( mk 1 ) ( copy h ) } ( mk 2 ) ^ ( string_len s ) }

@ g_7m b c → i { : String s ? c { : HP h ( mp 1 ) ? c { : HP j ( mp 2 ) ( copy j ) } ( copy h ) } ( mk 2 ) ^ ( string_len s ) }

@ g_7n b c → i { : String s ? c { : HP h ( mp 2 ) ? c { : HP j ( mp 1 ) ( copy j ) } ( copy h ) } ( mk 2 ) ^ ( string_len s ) }

@ g_7o b c → i { : String s ?? ( cpo ( mp 2 ) ) { T q → { : HP h ( mp 1 ) q } F → ( mk 1 ) } ^ ( string_len s ) }

@ g_7q b c → i { : ~ String s ( mk 5 ) = s ? c { : HP h ( mp 1 ) ( copy h ) } ( mk 2 ) ^ ( string_len s ) }

@ g_7r b c → i { : HP s ? c { : HP h ( mp 1 ) ( mp 4 ) } ( mp 2 ) ^ . s n }

@ g_7s b c → i { : String o ( mk 2 ) : String s ? c { : HP h ( mp 1 ) o } ( mk 3 ) ^ ( string_len s ) }

@ g_7t b c → i { : String s ? c { : ( Vec HP ) v ( vec_new [HP] ) ( vec_push [HP] v ( mp 1 ) ) ( vec_push [HP] v ( mp 2 ) ) ( copy ( vec_at [HP] v 1 ) ) } ( mk 2 ) ^ ( string_len s ) }

@ g_7v b c → i { : String s ? c { : HP h ( mp 1 ) : ( @ i ) k \ → i { ^ . h n } ( mk ( k ) ) } ( mk 2 ) ^ ( string_len s ) }

@ g_7x b c → i { : String s { : HP h ( mp 1 ) ? c ( copy h ) ( mk 3 ) } ^ ( string_len s ) }

@ g_8a b c → i { : String s ? c { : ( @ i ) k ( cap 1 ) ( mk ( k ) ) } ( mk 2 ) ^ ( string_len s ) }

@ g_8b b c → i { : s s ? c { : ( @ i ) k ( cap 1 ) ( nurl_str_int ( k ) ) } `aa` ^ ( nurl_str_len s ) }

@ g_8c b c → i { : ( @ i ) s ? c { : ( @ i ) k ( cap 1 ) ( cap 2 ) } ( cap 3 ) ^ ( s ) }

@ g_8d b c → i { : String s ?? ( cpo ( mp 3 ) ) { T q → { : ( @ i ) k ( cap 1 ) ( mk ( k ) ) } F → ( mk 1 ) } ^ ( string_len s ) }

@ g_8e b c → i { : ( @ i ) s ? c { : HP h ( mp 1 ) : ( @ i ) q ( cap 2 ) q } ( cap 3 ) ^ ( s ) }

@ g_8f b c → i { : ( @ i ) o ( cap 4 ) : ( @ i ) s ? c { : HP h ( mp 1 ) o } ( cap 3 ) ^ ( s ) }

@ g_8g b c → i { : ( @ i ) s ? c { : HP h ( mp 1 ) \ → i { ^ 4 } } ( cap 3 ) ^ ( s ) }

@ g_8i b c → i { : String s { : ( @ i ) k ( cap 1 ) ( mk ( k ) ) } ^ ( string_len s ) }

@ g_8j b c → i { : ( @ i ) s { : HP h ( mp 1 ) ( cap 2 ) } ^ ( s ) }

@ g_8k b c → i { : W q ? c { : HP h ( mp 1 ) ( mw h ) } ( mw ( mp 2 ) ) ^ . q n }

@ g_8m b c → i { : ( @ i ) s ( cpc2_8m ( cap 1 ) ) ^ ( s ) }

@ cpc2_8m ( @ i ) f → ( @ i ) { : i r ( f ) ^ ( cap 7 ) }

@ g_8n b c → i { : ( @ i ) s ? c { : HP h ( mp 1 ) ( cpc h ) } ( cap 3 ) : ( @ i ) t ? c { : HP h ( mp 2 ) ( cpc h ) } ( cap 3 ) ^ ( s ) }

@ g_8o b c → i { : ( @ i ) s ? c { : HP h ( mp 2 ) ( cpc h ) } ( cap 3 ) ^ ( s ) }

@ main → i {
    ( run \ → i { ^ ( g_6a T ) } `6a` )
    ( run \ → i { ^ ( g_6b T ) } `6b` )
    ( run \ → i { ^ ( g_6d T ) } `6d` )
    ( run \ → i { ^ ( g_6e T ) } `6e` )
    ( run \ → i { ^ ( g_6f T ) } `6f` )
    ( run \ → i { ^ ( g_6g T ) } `6g` )
    ( run \ → i { ^ ( g_6h T ) } `6h` )
    ( run \ → i { ^ ( g_6i T ) } `6i` )
    ( run \ → i { ^ ( g_6j T ) } `6j` )
    ( run \ → i { ^ ( g_6k T ) } `6k` )
    ( run \ → i { ^ ( g_6l T ) } `6l` )
    ( run \ → i { ^ ( g_6m T ) } `6m` )
    ( run \ → i { ^ ( g_6n T ) } `6n` )
    ( run \ → i { ^ ( g_6o T ) } `6o` )
    ( run \ → i { ^ ( g_6q T ) } `6q` )
    ( run \ → i { ^ ( g_6r T ) } `6r` )
    ( run \ → i { ^ ( g_6s T ) } `6s` )
    ( run \ → i { ^ ( g_6t T ) } `6t` )
    ( run \ → i { ^ ( g_7a T ) } `7a` )
    ( run \ → i { ^ ( g_7b T ) } `7b` )
    ( run \ → i { ^ ( g_7c T ) } `7c` )
    ( run \ → i { ^ ( g_7d T ) } `7d` )
    ( run \ → i { ^ ( g_7e T ) } `7e` )
    ( run \ → i { ^ ( g_7f T ) } `7f` )
    ( run \ → i { ^ ( g_7g T ) } `7g` )
    ( run \ → i { ^ ( g_7h T ) } `7h` )
    ( run \ → i { ^ ( g_7i T ) } `7i` )
    ( run \ → i { ^ ( g_7j T ) } `7j` )
    ( run \ → i { ^ ( g_7k T ) } `7k` )
    ( run \ → i { ^ ( g_7l T ) } `7l` )
    ( run \ → i { ^ ( g_7m T ) } `7m` )
    ( run \ → i { ^ ( g_7n T ) } `7n` )
    ( run \ → i { ^ ( g_7o T ) } `7o` )
    ( run \ → i { ^ ( g_7q T ) } `7q` )
    ( run \ → i { ^ ( g_7r T ) } `7r` )
    ( run \ → i { ^ ( g_7s T ) } `7s` )
    ( run \ → i { ^ ( g_7t T ) } `7t` )
    ( run \ → i { ^ ( g_7v T ) } `7v` )
    ( run \ → i { ^ ( g_7x T ) } `7x` )
    ( run \ → i { ^ ( g_8a T ) } `8a` )
    ( run \ → i { ^ ( g_8b T ) } `8b` )
    ( run \ → i { ^ ( g_8c T ) } `8c` )
    ( run \ → i { ^ ( g_8d T ) } `8d` )
    ( run \ → i { ^ ( g_8e T ) } `8e` )
    ( run \ → i { ^ ( g_8f T ) } `8f` )
    ( run \ → i { ^ ( g_8g T ) } `8g` )
    ( run \ → i { ^ ( g_8i T ) } `8i` )
    ( run \ → i { ^ ( g_8j T ) } `8j` )
    ( run \ → i { ^ ( g_8k T ) } `8k` )
    ( run \ → i { ^ ( g_8m T ) } `8m` )
    ( run \ → i { ^ ( g_8n T ) } `8n` )
    ( run \ → i { ^ ( g_8o T ) } `8o` )
    ^ 0
}
