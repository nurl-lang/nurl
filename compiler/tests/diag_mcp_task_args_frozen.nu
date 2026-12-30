// diag_mcp_task_args_frozen.nu
// A task's arguments are lent to every thread that holds a handle on it, with
// no lock: nothing changes them, but a copy is the caller's own.

$ `stdlib/ext/json.nu`
$ `stdlib/ext/mcp_tasks.nu`

@ main → i {
    : McpTaskStore store ( mcp_task_store_new )
    : McpTask t ( mcp_task_create store `tools/call` `weather` ( json_obj_new ) -1 0 )
    : Json own ( json_clone ( mcp_task_args t ) )
    ( json_obj_set own `city` ( json_str_lit `Helsinki` ) )
    ( json_obj_set ( mcp_task_args t ) `city` ( json_str_lit `Helsinki` ) )
    ^ 0
}
