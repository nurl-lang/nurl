// diag_sync_route_handler_changes_capture.nu
// A Route is shared by every thread that dispatches, a copy of a Router as well
// as the one a server holds: a handler that grows a Vec it captured is refused
// as it is registered. One that counts in an Atomic is not.

$ `stdlib/core/vec.nu`
$ `stdlib/ext/http_router.nu`
$ `stdlib/std/atomic.nu`

@ main → i {
    : ( Vec i ) seen ( vec_new [i] )
    : Atomic count ( atomic_new 0 )
    : Router r ( router_new )
    ( router_get r `/fine` \ HttpRequest q Params p → HttpResponse { ( atomic_add count 1 ) ^ ( response_text 200 `` ) } )
    ( router_get r `/seen` \ HttpRequest q Params p → HttpResponse { ( vec_push [i] seen 1 ) ^ ( response_text 200 `` ) } )
    ^ 0
}
