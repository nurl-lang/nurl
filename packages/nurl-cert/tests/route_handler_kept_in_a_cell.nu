// A route registered with a handler that captures nothing: the router keeps the closure in its route's cell (`Shared RouteImpl`), whose payload holds closures of class `send`; the handler literal is packed at that class (AGORA-1293).
$ `stdlib/ext/http_router.nu`

@ hello HttpRequest req Params params → HttpResponse {
    ^ ( response_text 200 `hello\n` )
}

@ main → i {
    : Router r ( router_new )
    ( router_get r `/` \ HttpRequest req Params params → HttpResponse { ^ ( hello req params ) } )
    ^ 0
}
