// A route registered with a handler that captures a String by name: the router keeps the closure in its route's cell, whose payload holds closures of class `send`, which capture nothing by name; refused (AGORA-1293).
$ `stdlib/ext/http_router.nu`

@ main → i {
    : String greet ( string_from `hello\n` )
    : Router r ( router_new )
    ( router_get r `/` \ HttpRequest req Params params → HttpResponse { ^ ( response_text 200 ( string_data greet ) ) } )
    ^ ( string_len greet )
}
