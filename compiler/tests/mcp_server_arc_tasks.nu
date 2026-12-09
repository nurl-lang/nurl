// Regression: an MCP server with a task store, held in an Arc, answers
// tasks/get from two threads at once - the shape agora and anomaly serve
// /mcp in. The dispatch changes only the store it reads out of the server,
// and the store takes its own lock (`% Sync`): nothing inside the Arc's
// payload changes in place. The ownership engine took the library's answer
// for that dispatch (a change through a handle read out of the server, the
// walk's `ireallocs`) as a change of the payload, without asking the thread
// rules whether the handle orders it, and refused the program. Returns the
// failure count.
//
// requires: live

$ `stdlib/ext/mcp_server.nu`
$ `stdlib/ext/mcp_tasks.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/atomic.nu`

// A tasks/get for `id`, from a client that declared the tasks extension.
@ tasks_get s id → Json {
    : Json req ( json_obj_new )
    ( json_obj_set req `jsonrpc` ( json_str_lit `2.0` ) )
    ( json_obj_set req `id` ( json_int 1 ) )
    ( json_obj_set req `method` ( json_str_lit `tasks/get` ) )
    : Json params ( json_obj_new )
    : Json ext ( json_obj_new )
    ( json_obj_set ext ( mcp_tasks_ext_id ) ( json_obj_new ) )
    : Json caps ( json_obj_new )
    ( json_obj_set caps `extensions` ext )
    : Json meta ( json_obj_new )
    ( json_obj_set meta `io.modelcontextprotocol/clientCapabilities` caps )
    ( json_obj_set params `_meta` meta )
    ( json_obj_set params `taskId` ( json_str_lit id ) )
    ( json_obj_set req `params` params )
    ^ req
}

// How many of `n` tasks/get calls through the shared server found the task.
@ ask_many ( Arc McpServer ) srv s id i n → i {
    : ~ i found 0
    : ~ i k 0
    ~ < k n {
        : Json req ( tasks_get id )
        : Json ctx ( json_obj_new )
        ?? ( mcp_server_envelope_as ( arc_get [McpServer] srv ) req ctx ) {
            T resp → {
                ?? ( json_obj_get resp `result` ) {
                    T _r → { = found + found 1 }
                    F _ → {}
                }
            }
            F → {}
        }
        = k + k 1
    }
    ^ found
}

@ main → i {
    : ~ i fails 0
    : McpTaskStore store ( mcp_task_store_new )
    : McpTask job ( mcp_task_create store `tools/call` `long` ( json_obj_new ) -1 0 )
    : McpServer s ( mcp_server_new `arc-tasks` `1.0.0` )
    ( mcp_server_set_task_store s ( McpTaskStore_share store ) \ → v {} )
    : ( Arc McpServer ) srv ( arc_new [McpServer] s )
    : ( Arc McpServer ) srv2 ( arc_clone [McpServer] srv )
    : String id ( string_from ( mcp_task_id job ) )
    : String id2 ( string_from ( mcp_task_id job ) )
    : Atomic got ( atomic_new 0 )
    : ( @ v ) work \ → v { ( atomic_add got ( ask_many srv2 ( string_data id2 ) 200 ) ) }
    ?? ( thread_spawn work ) {
        T th → {
            : i mine ( ask_many srv ( string_data id ) 200 )
            ( thread_join th )
            ? != mine 200 { ( nurl_print `  FAIL main-thread lookups\n` ) = fails + fails 1 } {}
        }
        F _ → { ( nurl_print `  FAIL spawn\n` ) = fails + fails 1 }
    }
    ? != ( atomic_load got ) 200 {
        ( nurl_print `  FAIL worker lookups\n` ) = fails + fails 1
    } {}
    ? == fails 0 { ( nurl_print `mcp_server_arc_tasks: all checks PASS\n` ) } {}
    ^ fails
}
