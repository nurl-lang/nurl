// result_of_a_call_whose_temporarys_destructor_panics_runs_clean: `: String s ( copy ( mk ) )` where the `% Drop` of the temporary panics when the call is over: the result is in hand, and no binding has it yet.
// Guard for AGORA-1905: what was in hand then was released by nobody.
// map: §7.2 | A2 | runs-clean | - | a call's result is on the journal while its temporaries are released: a destructor of one that panics releases it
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

@ g_5a b c → i { : String s ( copy ( mp 1 ) ) ^ ( string_len s ) }

@ g_5b b c → i { : String s ( copy ( mp 2 ) ) ^ ( string_len s ) }

@ g_5c b c → i { : H s ( cph ( mp 1 ) ) ^ . s n }

@ g_5d b c → i { : ?String s ( cpo ( mp 1 ) ) ^ 1 }

@ g_5e b c → i { : ( @ i ) s ( cpc ( mp 1 ) ) ^ ( s ) }

@ g_5f b c → i { : s z ( cps ( mp 1 ) ) ^ ( nurl_str_len z ) }

@ g_5g b c → i { : ( Vec String ) z ( cpv ( mp 1 ) ) ^ ( vec_len [String] z ) }

@ g_5h b c → i { : String s ( lendt ( mp 1 ) ) ^ ( string_len s ) }

@ g_5i b c → i { : String s ( lendt ( mp 2 ) ) ^ ( string_len s ) }

@ g_5j b c → i { : String s ( two ( mp 1 ) ( mp 2 ) ) ^ ( string_len s ) }

@ g_5k b c → i { : String s ( two ( mp 2 ) ( mp 1 ) ) ^ ( string_len s ) }

@ g_5l b c → i { ^ ( num ( mp 1 ) ) }

@ g_5m b c → i { ^ ( st ( copy ( mp 1 ) ) ) }

@ g_5n b c → i { ^ + ( st ( copy ( mp 2 ) ) ) ( st ( copy ( mp 1 ) ) ) }

@ g_5o b c → i { : String s ( any ( mp 1 ) c ) ^ ( string_len s ) }

@ g_5p b c → i { : String s ( any ( mp 1 ) ! c ) ^ ( string_len s ) }

@ g_5q b c → i { : HP h ( mp 1 ) : String s ( any h c ) ^ ( string_len s ) }

@ g_5r b c → i { : String s ( say ( mp 1 ) ) ^ ( string_len s ) }

@ g_5s b c → i { : ( @ String HP ) k \ HP h → String { ^ ( mk 3 ) } : String s ( k ( mp 1 ) ) ^ ( string_len s ) }

@ g_5t b c → i { : ~ String s ( mk 9 ) = s ( copy ( mp 1 ) ) ^ ( string_len s ) }

@ g_5u b c → i { : ( Vec String ) v ( vec_new [String] ) ( vec_push [String] v ( copy ( mp 1 ) ) ) ^ 1 }

@ g_5v b c → i { : H q @ H { 4 ( copy ( mp 1 ) ) } ^ . q n }

@ g_5w b c → i { : W q ( mw ( mp 1 ) ) ^ . q n }

@ g_5x b c → i { : ~ i k 0 ~ < k 3 { : String s ( copy ( mp + k 2 ) ) = k + k 1 } : String s ( copy ( mp 1 ) ) ^ ( string_len s ) }

@ g_5y b c → i { : String s ? c ( copy ( mp 1 ) ) ( mk 1 ) ^ ( string_len s ) }

@ g_5z b c → i { ^ ( string_len . ( cph ( mp 1 ) ) t ) }

@ main → i {
    ( run \ → i { ^ ( g_5a T ) } `5a` )
    ( run \ → i { ^ ( g_5b T ) } `5b` )
    ( run \ → i { ^ ( g_5c T ) } `5c` )
    ( run \ → i { ^ ( g_5d T ) } `5d` )
    ( run \ → i { ^ ( g_5e T ) } `5e` )
    ( run \ → i { ^ ( g_5f T ) } `5f` )
    ( run \ → i { ^ ( g_5g T ) } `5g` )
    ( run \ → i { ^ ( g_5h T ) } `5h` )
    ( run \ → i { ^ ( g_5i T ) } `5i` )
    ( run \ → i { ^ ( g_5j T ) } `5j` )
    ( run \ → i { ^ ( g_5k T ) } `5k` )
    ( run \ → i { ^ ( g_5l T ) } `5l` )
    ( run \ → i { ^ ( g_5m T ) } `5m` )
    ( run \ → i { ^ ( g_5n T ) } `5n` )
    ( run \ → i { ^ ( g_5o T ) } `5o` )
    ( run \ → i { ^ ( g_5p T ) } `5p` )
    ( run \ → i { ^ ( g_5q T ) } `5q` )
    ( run \ → i { ^ ( g_5r T ) } `5r` )
    ( run \ → i { ^ ( g_5s T ) } `5s` )
    ( run \ → i { ^ ( g_5t T ) } `5t` )
    ( run \ → i { ^ ( g_5u T ) } `5u` )
    ( run \ → i { ^ ( g_5v T ) } `5v` )
    ( run \ → i { ^ ( g_5w T ) } `5w` )
    ( run \ → i { ^ ( g_5x T ) } `5x` )
    ( run \ → i { ^ ( g_5y T ) } `5y` )
    ( run \ → i { ^ ( g_5z T ) } `5z` )
    ^ 0
}
