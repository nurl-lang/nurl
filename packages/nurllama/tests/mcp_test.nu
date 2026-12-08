// nurllama/tests/mcp_test.nu — the web chat's MCP servers (src/mcp.nu)
// with tests/mcp_echo.py as their programs and server, no model:
//   1. a config file that is not a JSON object is not written over, and
//      nothing is added
//   2. every tool gets a name of its own, the names made here counted
//      too, and each name calls the tool it was given for
//   3. a reply's names call the servers they meant then: one removed or
//      replaced since fails, the call not made
//   4. a program that exits in a call: that call's outcome is unknown and
//      it is not sent again; the program is started again for the next
//   5. a server that ended its HTTP session: the call fails at once, not
//      made, while it is opened again on a thread of its own (its
//      initialize answers 2 s late), and then the call is made; one that
//      broke off in a call is not sent it again
//   6. a server that takes long to start holds nothing up: the list, the
//      offer and the other servers' calls go on, and a server added
//      under its name meanwhile is not changed by what came of it
//   7. one removed while it starts is removed at once, and what came of
//      its start does not bring it back
//
// Run by tests/webui_test.sh:
//   mcp_test ROOT ECHO_PY HTTP_PORT HANG_PORT DIED_FILE

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/ext/json.nu`
$ `stdlib/ext/mcp_conn.nu`
$ `src/config.nu`
$ `src/weblog.nu`
$ `src/mcp.nu`

: ~ i g_pass 0

: ~ i g_fail 0

@ check s name b ok → v {
    ? ok { = g_pass + g_pass 1 ( nurl_print `  PASS ` ) } { = g_fail + g_fail 1 ( nurl_print `  FAIL ` ) }
    ( nurl_println name )
}

@ is String t s lit → b { ^ != 0 ( nurl_str_eq ( string_data t ) lit ) }

@ num s t → i { ^ ?? ( string_to_int ( string_from t ) ) { T n → n F _ → 0 } }

@ has String t s part → b { ^ >= ( nurl_str_find ( string_data t ) part ) 0 }

// {"command": "python3", "args": [echo, more…], "env": {"MARK", "DIED"}}
@ ent_cmd s echo s mark s died s more → Json {
    : Json e ( json_obj_new )
    : b _1 ( json_obj_set e `command` ( json_str_lit `python3` ) )
    : Json a ( json_arr_new )
    : b _2 ( json_arr_push a ( json_str_lit echo ) )
    ? > ( nurl_str_len more ) 0 {
        : ( Vec String ) ps ( string_split ( string_from more ) ` ` )
        : ~ i k 0
        ~ < k ( vec_len [String] ps ) {
            : b _p ( json_arr_push a ( json_str_lit ( string_data ( vec_at [String] ps k ) ) ) )
            = k + k 1
        }
    } {}
    : b _3 ( json_obj_set e `args` a )
    : Json env ( json_obj_new )
    : b _4 ( json_obj_set env `MARK` ( json_str_lit mark ) )
    : b _5 ( json_obj_set env `DIED` ( json_str_lit died ) )
    : b _6 ( json_obj_set e `env` env )
    ^ e
}

@ ent_url i port s path b token → Json {
    : String u ( string_from `http://127.0.0.1:` )
    ( string_push_int u port )
    ( string_push_str u path )
    : Json e ( json_obj_new )
    : b _1 ( json_obj_set e `url` ( json_str_lit ( string_data u ) ) )
    ? token {
        : Json h ( json_obj_new )
        : b _2 ( json_obj_set h `Authorization` ( json_str_lit `Bearer t0k` ) )
        : b _3 ( json_obj_set e `headers` h )
    } {}
    ^ e
}

@ text_arg s t → Json {
    : Json a ( json_obj_new )
    : b _1 ( json_obj_set a `text` ( json_str_lit t ) )
    ^ a
}

// The offer's names, in order, joined by spaces.
@ names McpOffer o → String {
    : ~ String out ( string_new )
    : ~ i k 0
    ~ < k ( vec_len [McpTool] . o names ) {
        ? > k 0 { ( string_push_char out 32 ) } {}
        ( string_push_str out ( string_data . ( vec_at [McpTool] . o names k ) alias ) )
        = k + k 1
    }
    ^ out
}

// The status of `name` in the list ("" none).
@ status_of s name → String {
    : Json l ( mcp_list_json )
    : ~ i k 0
    ~ < k ( json_arr_len l ) {
        ?? ( json_arr_get l k ) {
            T o → {
                : s n ?? ( json_obj_get o `name` ) { T v → ( json_as_str v ) F → `` }
                ? != 0 ( nurl_str_eq n name ) {
                    ^ ( string_from ?? ( json_obj_get o `status` ) { T v → ( json_as_str v ) F → `` } )
                } {}
            }
            F → {}
        }
        = k + k 1
    }
    ^ ( string_new )
}

@ lines_in s path → i {
    ?? ( read_file path ) {
        T t → {
            : ~ i n 0
            : ~ i k 0
            ~ < k ( string_len t ) {
                ? == ( string_get t k ) 10 { = n + n 1 } {}
                = k + k 1
            }
            ^ n
        }
        F _ → { ^ 0 }
    }
}

// Wait (10 s at most) until `name` runs again.
@ wait_running s name → v {
    : ~ i k 0
    ~ & < k 500 ! ( is ( status_of name ) `running` ) {
        ( sleep_ms 20 )
        = k + k 1
    }
}

@ call_says McpOffer o s name s arg → String {
    : McpText r ( mcp_call o name ( text_arg arg ) )
    : String out ( string_from ? . r err `E:` `` )
    ( string_push_str out ( string_data . r text ) )
    ^ out
}

@ main → i {
    : String root ( string_from ( nurl_argv_get 1 ) )
    : s echo ( nurl_argv_get 2 )
    : i hport ( num ( nurl_argv_get 3 ) )
    : i gport ( num ( nurl_argv_get 4 ) )
    : s died ( nurl_argv_get 5 )
    : String cfgp ( cfg_path root )

    // 1. a config that is not JSON
    ?? ( write_file ( string_data cfgp ) `not json` ) { T _ → {} F _ → {} }
    : String why ( mcp_add root `a` ( ent_cmd echo `a` died `` ) )
    : b kept ?? ( read_file ( string_data cfgp ) ) { T t → != 0 ( nurl_str_eq ( string_data t ) `not json` ) F _ → F }
    ( check `a config that is not a JSON object is not written over, and the server is not added` & & ( has why `is not a JSON object` ) kept == 0 ( json_arr_len ( mcp_list_json ) ) )
    : b loads ?? ( cfg_mcp_load root ) { T _ → T F _ → F }
    ( check `… and reading its servers is an error, not none` ! loads )
    ?? ( write_file ( string_data cfgp ) `{"host":"127.0.0.1"}` ) { T _ → {} F _ → {} }

    // 2. names
    : String w1 ( mcp_add root `a` ( ent_cmd echo `a` died `--names b__echo` ) )
    : String w2 ( mcp_add root `b` ( ent_cmd echo `b` died `` ) )
    : String w3 ( mcp_add root `c` ( ent_cmd echo `c` died `--names b__echo_2` ) )
    : McpOffer o1 ( mcp_offer )
    : String ns ( names o1 )
    ( check `every tool has a name of its own, made names counted too` & & == 0 ( string_len w1 ) == 0 ( string_len w2 ) & == 0 ( string_len w3 ) != 0 ( nurl_str_eq ( string_data ns ) `echo fail b__echo b__echo_2 b__fail c__echo c__fail c__b__echo_2` ) )
    ( nurl_println ( string_data ns ) )
    ( check `… and each name calls the tool it names` & & ( is ( call_says o1 `b__echo` `x` ) `[a] x` ) ( is ( call_says o1 `b__echo_2` `x` ) `[b] x` ) ( is ( call_says o1 `c__b__echo_2` `x` ) `[c] x` ) )

    // 3. a reply's names
    : String w4 ( mcp_add root `b` ( ent_cmd echo `b2` died `` ) )
    : String r1 ( call_says o1 `b__echo_2` `x` )
    ( check `a server replaced after the offer is not called by its old name` & ( has r1 `E:` ) ( has r1 `it was replaced after this reply began: the call was not made` ) )
    ( nurl_println ( string_data r1 ) )
    : ~ String why2 ( string_new )
    : i rm ( mcp_remove root `c` why2 )
    : String r2 ( call_says o1 `c__echo` `x` )
    ( check `… nor one removed` & == rm 1 & ( has r2 `E:` ) ( has r2 `it was removed after this reply began` ) )
    : McpOffer o2 ( mcp_offer )
    ( check `… and a new offer calls the new one` ( is ( call_says o2 `b__echo_2` `x` ) `[b2] x` ) )

    // 4. a program that exits in a call
    : String w5 ( mcp_add root `d` ( ent_cmd echo `d` died `--more` ) )
    : McpOffer o3 ( mcp_offer )
    : String r3 ( call_says o3 `die` `` )
    ( nurl_println ( string_data r3 ) )
    ( check `a program that exits in a call: the outcome is unknown, the call not sent again` & & == 0 ( string_len w5 ) ( has r3 `whether the call was done is not known; it is not sent again` ) == 1 ( lines_in died ) )
    ( wait_running `d` )
    ( check `… and it is started again for the next call` ( is ( call_says o3 `d__echo` `y` ) `[d] y` ) )

    // 5. an HTTP server's session
    : String w6 ( mcp_add root `w` ( ent_url hport `/mcp` T ) )
    : McpOffer o4 ( mcp_offer )
    : String r4 ( call_says o4 `w__end` `` )
    : i t5 ( now_ms )
    : String r5 ( call_says o4 `w__echo` `z` )
    : i took5 - ( now_ms ) t5
    : String st5 ( status_of `w` )
    ( nurl_println ( string_data r5 ) )
    ( check `a server that ended its session: the call fails at once, not made, while it is opened again` & & & == 0 ( string_len w6 ) ( is r4 `the session is over` ) ( has r5 `it is starting again: the call was not made; call the tool again` ) & < took5 1000 ( is st5 `starting` ) )
    ( wait_running `w` )
    : String r5b ( call_says o4 `w__echo` `z` )
    ( check `… and once it runs the call is made` ( is r5b `z` ) )
    : String r6 ( call_says o4 `w__die` `` )
    ( nurl_println ( string_data r6 ) )
    ( check `one that broke off in a call is not sent it again` & ( has r6 `whether the call was done is not known` ) == 2 ( lines_in died ) )

    // 6. a slow start holds nothing up
    : String rt ( string_clone root )
    : i gp gport
    : !Thread ThreadErr th ( thread_spawn_owned \ → v { : String _w ( mcp_add rt `slow` ( ent_url gp `/mcp` F ) ) } )
    : ~ i k 0
    ~ & < k 50 ! ( is ( status_of `slow` ) `starting` ) {
        ( sleep_ms 20 )
        = k + k 1
    }
    : i t0 ( now_ms )
    : String st ( status_of `slow` )
    : McpOffer o5 ( mcp_offer )
    : String r7 ( call_says o5 `b__echo_2` `q` )
    : String w7 ( mcp_add root `slow` ( ent_cmd echo `s2` died `` ) )
    : i took - ( now_ms ) t0
    ( check `a server that is starting holds up neither the list, the offer nor the other servers' calls` & & ( is st `starting` ) ( is r7 `[b2] q` ) < took 2000 )
    ?? th { T t → { : i _j ( thread_join t ) } F _ → {} }
    : McpOffer o6 ( mcp_offer )
    ( check `… and what came of it does not change the server added under its name meanwhile` & & == 0 ( string_len w7 ) ( is ( status_of `slow` ) `running` ) ( is ( call_says o6 `slow__echo` `r` ) `[s2] r` ) )

    // 7. a server removed while it starts stays removed
    : String rt2 ( string_clone root )
    : !Thread ThreadErr th2 ( thread_spawn_owned \ → v { : String _w ( mcp_add rt2 `slow2` ( ent_url gp `/mcp` F ) ) } )
    = k 0
    ~ & < k 50 ! ( is ( status_of `slow2` ) `starting` ) {
        ( sleep_ms 20 )
        = k + k 1
    }
    : String st2 ( status_of `slow2` )
    : ~ String why3 ( string_new )
    : i t2 ( now_ms )
    : i rm2 ( mcp_remove root `slow2` why3 )
    : i took2 - ( now_ms ) t2
    ?? th2 { T t → { : i _j ( thread_join t ) } F _ → {} }
    : b saved ?? ( cfg_mcp_load root ) { T ms → ( json_obj_has ms `slow2` ) F _ → T }
    ( check `a server removed while it starts: removed at once, and its start does not bring it back` & & & ( is st2 `starting` ) == rm2 1 < took2 2000 & == 0 ( string_len ( status_of `slow2` ) ) ! saved )

    : String sum ( string_from `mcp_test: ` )
    ( string_push_int sum g_pass )
    ( string_push_str sum ` passed, ` )
    ( string_push_int sum g_fail )
    ( string_push_str sum ` failed` )
    ( nurl_println ( string_data sum ) )
    ^ ? == g_fail 0 0 1
}
