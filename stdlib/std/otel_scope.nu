// stdlib/std/otel_scope.nu — instrumentation scopes: which library, in which
// version, a span, a metric or a log record comes from.
//
//   ( otel_scope name version )  → i   its number, the same for the same two
//
// A library asks once and keeps the number:
//
//   : ~ i g_scope 0
//   @ scope → i {
//       ? == g_scope 0 { = g_scope ( otel_scope `my-library` `1.4.0` ) } {}
//       ^ g_scope
//   }
//
// Scope 0 is the program itself, with no name of its own. A program has a
// handful of scopes; past 256 names, a new one is counted to the program.

$ `stdlib/core/mem.nu`
$ `stdlib/core/rcbox.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/thread.nu`

: OtelScope { String name String version }

: i OTEL_SCOPES_MAX 256

: OtelScopes { ( Locked ( Vec OtelScope ) ) all }

// Made as the first one asks for it, and kept: every program that speaks HTTP
// has this module. (Slot 14 of the runtime's; stdlib/std/tls_server.nu.)
@ __otel_scopes → *OtelScopes {
    : *OtelScopes there ( shared_published [OtelScopes] 14 )
    ? != 0 # i there { ^ there } {}
    : ( Vec OtelScope ) v ( vec_new [OtelScope] )
    ( vec_push [OtelScope] v @ OtelScope { ( string_new ) ( string_new ) } )
    ^ ( shared_publish_once [OtelScopes] 14 ( shared_new [OtelScopes] @ OtelScopes { ( locked_new [( Vec OtelScope )] v ) } ) )
}

@ otel_scope s name s version → i {
    ^ ( locked_apply [( Vec OtelScope ) i] . ( __otel_scopes ) all \ inout ( Vec OtelScope ) v → i {
        : i n ( vec_len [OtelScope] v )
        : ~ i k 0
        ~ < k n {
            : OtelScope s ( vec_at [OtelScope] v k )
            ? & != 0 ( nurl_str_eq ( string_data . s name ) name ) != 0 ( nurl_str_eq ( string_data . s version ) version ) { ^ k } {}
            = k + k 1
        }
        ? >= n OTEL_SCOPES_MAX { ^ 0 } {}
        ( vec_push [OtelScope] v @ OtelScope { ( string_from name ) ( string_from version ) } )
        ^ n
    } )
}

// Every scope so far, by its number.
@ otel_scopes → ( Vec OtelScope ) { ^ ( locked_get [( Vec OtelScope )] . ( __otel_scopes ) all ) }
