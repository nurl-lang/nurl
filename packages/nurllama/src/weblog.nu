// packages/nurllama/src/weblog.nu — the server's live log.
//
// Every line the server has to say goes to stdout (the log file a
// background server writes) AND into a ring of the last WEBLOG_KEEP lines
// that the web UI's log drawer polls (GET /web/log?since=N). Lines are
// numbered; a client asks for those after the last number it has, so a
// poll costs nothing when nothing happened.
//
//   ( weblog msg )            → v       log a line
//   ( weblog_json since )     → String  {"seq":N,"lines":[{"n","t","msg"}…]}

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/ext/json.nu`

: i WEBLOG_KEEP 500

: WebLogLine {
    i n
    i t  // unix ms
    String msg
}

: WebLog {
    ( Vec WebLogLine ) lines
    i seq
}

@ __weblog0 → ( Locked WebLog ) { ^ ( locked_new [WebLog] @ WebLog { ( vec_new [WebLogLine] ) 0 } ) }

: ( Locked WebLog ) g_weblog ( __weblog0 )

@ weblog s msg → v {
    : i t ( now_ms )
    : String line ( time_format ( time_local / t 1000 ) `%H:%M:%S ` )
    ( string_push_str line msg )
    ( nurl_println ( string_data line ) )
    ( nurl_flush_stdout )  // a background server's stdout is a file: no line buffering
    : ~ WebLog w ( locked_take [WebLog] g_weblog )
    = . w seq + . w seq 1
    ( vec_push [WebLogLine] . w lines @ WebLogLine { . w seq t ( string_from msg ) } )
    // (trimmed once it holds twice the keep, to the last WEBLOG_KEEP: a
    // copy every WEBLOG_KEEP lines, and never fewer than the promised)
    ? > ( vec_len [WebLogLine] . w lines ) * 2 WEBLOG_KEEP {
        : ( Vec WebLogLine ) keep ( vec_new [WebLogLine] )
        : ~ i k - ( vec_len [WebLogLine] . w lines ) WEBLOG_KEEP
        ~ < k ( vec_len [WebLogLine] . w lines ) {
            : WebLogLine l ( vec_at [WebLogLine] . w lines k )
            ( vec_push [WebLogLine] keep @ WebLogLine { . l n . l t ( string_clone . l msg ) } )
            = k + k 1
        }
        = . w lines keep
    } {}
    ( locked_restore [WebLog] g_weblog w )
}

@ weblog_json i since → String {
    : Json arr ( json_arr_new )
    : ~ WebLog w ( locked_take [WebLog] g_weblog )
    : i seq . w seq
    : ~ i k 0
    ~ < k ( vec_len [WebLogLine] . w lines ) {
        : WebLogLine l ( vec_at [WebLogLine] . w lines k )
        ? > . l n since {
            : Json o ( json_obj_new )
            : b _1 ( json_obj_set o `n` ( json_int . l n ) )
            : b _2 ( json_obj_set o `t` ( json_int . l t ) )
            : b _3 ( json_obj_set o `msg` ( json_str_lit ( string_data . l msg ) ) )
            : b _4 ( json_arr_push arr o )
        } {}
        = k + k 1
    }
    ( locked_restore [WebLog] g_weblog w )
    : Json o ( json_obj_new )
    : b _5 ( json_obj_set o `seq` ( json_int seq ) )
    : b _6 ( json_obj_set o `lines` arr )
    ^ ( json_stringify o )
}
