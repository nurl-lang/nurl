// tests/mcp_echo.nu — a small MCP server over stdio for ncode's tests.
// One tool, `echo` (or the name --tool gives), answers its `text` back. Like the Python SDK's
// servers, it refuses every request that comes before the client's
// `notifications/initialized`, so a client that skips that part of the
// handshake sees its tool calls fail.

$ `stdlib/ext/json.nu`
$ `stdlib/ext/mcp.nu`
$ `stdlib/std/args.nu`

@ str_of Json j s k → s {
    ?? ( json_obj_get j k ) { T v → { ^ ( json_as_str v ) } F → {} }
    ^ ``
}

@ tools s name → Json {
    : Json schema ( mcp_schema_of1 `text` `string` `what to echo` T )
    : ( Vec Json ) ts ( vec_new [Json] )
    ( vec_push [Json] ts ( mcp_tool_descriptor name `Echo the text back.` schema ) )
    ^ ( mcp_tools_list_result ts )
}

@ call s name Json params → Json {
    ? != 0 ( nurl_str_eq ( str_of params `name` ) name ) {} { ^ ( mcp_tool_result_error `no such tool` ) }
    : String out ( string_from name )
    ( string_push_str out `: ` )
    ?? ( json_obj_get params `arguments` ) {
        T a → { ( string_push_str out ( str_of a `text` ) ) }
        F → {}
    }
    ^ ( mcp_tool_result_text ( string_data out ) )
}

@ main → i {
    : ArgParser ap ( args_new `mcp_echo` `an MCP echo server for ncode's tests` )
    ( args_opt ap `tool` 116 `NAME` `the tool's name (default echo)` )
    ? ( args_parse_argv ap ) {} { ^ 2 }
    : String tool ( args_value_or ap `tool` `echo` )
    : ~ b ready F
    : ~ b going T
    ~ going {
        ?? ( mcp_read_request ) {
            F _ → { = going F }
            T req → {
                : String method ( string_from ( str_of req `method` ) )
                : Json id ?? ( json_obj_get req `id` ) { T v → ( json_clone v ) F → ( json_null ) }
                : b is_request ( json_obj_has req `id` )
                ? != 0 ( nurl_str_eq ( string_data method ) `notifications/initialized` ) { = ready T } {}
                ? is_request {
                    ? != 0 ( nurl_str_eq ( string_data method ) `initialize` ) {
                        ( mcp_send_message ( mcp_response_result id ( mcp_initialize_result `mcp_echo` `0.1.0` ) ) )
                    } {
                        ? ready {
                            ? != 0 ( nurl_str_eq ( string_data method ) `tools/list` ) {
                                ( mcp_send_message ( mcp_response_result id ( tools ( string_data tool ) ) ) )
                            } {
                                ? != 0 ( nurl_str_eq ( string_data method ) `tools/call` ) {
                                    : Json params ?? ( json_obj_get req `params` ) { T p → ( json_clone p ) F → ( json_obj_new ) }
                                    ( mcp_send_message ( mcp_response_result id ( call ( string_data tool ) params ) ) )
                                } { ( mcp_send_message ( mcp_response_error id -32601 `method not found` ) ) }
                            }
                        } { ( mcp_send_message ( mcp_response_error id -32002 `not initialized: send notifications/initialized first` ) ) }
                    }
                } {}
            }
        }
    }
    ^ 0
}
