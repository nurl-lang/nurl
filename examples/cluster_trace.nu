// examples/cluster_trace.nu — one trace across two programs.
//
// The server registers `trace_echo`, a handler that returns the trace id
// it is CURRENTLY running under — i.e. the id the client put in the
// outgoing W3C `traceparent` header. The client starts a trace, calls the
// server, and checks the id it gets back equals its own: proof the trace
// propagated across the hop (the basis for correlating logs across a
// fan-out without a central collector).
//
//   ./nurl.sh examples/cluster_trace.nu server 9700
//   ./nurl.sh examples/cluster_trace.nu client 9700

$ `stdlib/core/string.nu`
$ `stdlib/std/async.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/ext/json.nu`
$ `stdlib/std/trace.nu`
$ `stdlib/ext/cluster.nu`

@ run_server i port → i {
    : Registry reg ( registry_new )
    // Echo back the trace id this handler runs under (set from the
    // incoming traceparent by registry_handler).
    ( registry_register reg `trace_echo`
    \ Json a → !Json ClusterErr { ^ @ !Json ClusterErr { T ( json_str_lit ( string_data ( trace_id_hex ( trace_current ) ) ) ) } } )
    ( nurl_print `trace server on 127.0.0.1:` ) ( nurl_println_int port )
    : !v NetErr sr ( cluster_serve `127.0.0.1` port reg )
    ?? sr { T _ → {} F _ → {} }
    ^ 0
}

@ run_client i port → i {
    : TraceScope _trace ( trace_enter ( span_context_root ) )
    : String mine ( trace_id_hex ( trace_current ) )
    ( nurl_print `client trace = ` ) ( nurl_println ( string_data mine ) )

    : Node n ( node_new `127.0.0.1` port )
    ^ ?? ( call_remote n `trace_echo` ( json_null ) ) {
        T res → {
            : s seen ( json_str_data res )
            ( nurl_print `server saw  = ` ) ( nurl_println seen )
            ( nurl_print `propagated: ` )
            ( nurl_println ? != 0 ( nurl_str_eq seen ( string_data mine ) ) `YES` `NO` )
            0
        }
        F _ → { ( nurl_println `call failed` ) 1 }
    }
}

@ main → i {
    : i argc ( env_args_count )
    ? < argc 3 { ( nurl_print `usage: cluster_trace server|client <port>\n` ) ^ 1 } {}
    : String mode ( env_arg 1 )
    : String ps ( env_arg 2 )
    : i port ( nurl_str_to_int ( string_data ps ) )
    : i rc ? != 0 ( nurl_str_eq ( string_data mode ) `server` )
    ( run_server port )
    ( run_client port )
    ^ rc
}
