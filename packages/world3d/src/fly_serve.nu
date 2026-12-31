// world3d/fly_serve.nu — serves the page that flies, and the worlds it asks for.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/thread.nu`
$ `deps/http/src/http.nu`
$ `asked.nu`
$ `fly.nu`
$ `fly_page.nu`

// The last world that was made, and its seed; 0 before the first.
: _Made { GpuKit card i seed ( Vec u ) bytes }

@ __page i seed → String {
    : ~ String o ( string_from ( fly_head ) )
    ( string_push_str o ( fly_shaders ) )
    ( string_push_str o `<script>const SEED = ` )
    ( string_push_int o seed )
    ( string_push_str o `;</script>` )
    ( string_push_str o ( fly_engine ) )
    ^ o
}

// A seed is a number from 1 on; 0 for none.
@ __seed_of HttpRequest rq → i {
    ^ ?? ( query_value ( slice_of_str ( string_data . rq query ) ) `seed` ) {
        T x → ?? ( string_to_int ( string_from_slice x 0 ( slice_len [u] x ) ) ) { T n → ? & > n 0 < n 1000000000 n 0 F _ → 0 }
        F → 0
    }
}

// Serve worlds on `host` and `port` until interrupted; the page begins with the world
// of `seed`, or with any where that is 0. `names`: other names it is asked for by, with
// commas between them.
@ fly_serve i seed s host i port s names → i {
    : GpuKit kit ( gk_open_best )
    ? ( gk_ok kit ) {} { ( nurl_eprintln `world3d: no graphics card, and no C++ compiler to do without one` ) ^ 1 }
    : String page ( __page seed )
    : String here ( asked_names host names )
    : GpuKit mine ( GpuKit_share kit )
    : ( Locked _Made ) held ( locked_new [_Made] @ _Made { kit 0 ( vec_new [u] ) } )
    : HttpApp a ( http_app_new )
    ( http_app_get a `/` \ HttpRequest rq Params _p → HttpResponse {
        ? ( from_us rq ( string_data here ) T ) {} { ^ ( response_text 403 `not from here` ) }
        : HttpResponse r ( response_new 200 )
        ( response_set_header r `Content-Type` `text/html; charset=utf-8` )
        ( response_set_header r `Cache-Control` `no-store` )
        ( response_set_body_str r ( string_data page ) )
        ^ r
    } )
    ( http_app_get a `/world` \ HttpRequest rq Params _p → HttpResponse {
        ? ( from_us rq ( string_data here ) F ) {} { ^ ( response_text 403 `not from here` ) }
        : i want ( __seed_of rq )
        ? == want 0 { ^ ( response_text 400 `a world has a seed from 1 to 999999999` ) } {}
        : b _b ( gk_bind_thread mine )
        : HttpResponse r ( response_new 200 )
        ( locked_update [_Made] held \ inout _Made m → v {
            ? == . m seed want {} {
                = . m bytes ( fly_pack . m card ( fly_plan want ) )
                = . m seed want
            }
            ( response_set_body_bytes r . m bytes )
        } )
        ( response_set_header r `Content-Type` `application/octet-stream` )
        ( response_set_header r `Cache-Control` `no-store` )
        ^ r
    } )
    // (nothing but the way there and back, for the page to time)
    ( http_app_get a `/ping` \ HttpRequest rq Params _p → HttpResponse {
        ? ( from_us rq ( string_data here ) F ) {} { ^ ( response_text 403 `not from here` ) }
        : HttpResponse r ( response_text 200 `.` )
        ( response_set_header r `Cache-Control` `no-store` )
        ^ r
    } )
    ( http_app_quiet a )
    ( http_app_workers a 4 )
    ( nurl_print `http://` ) ( nurl_print host ) ( nurl_print `:` ) ( nurl_println ( nurl_str_int port ) )
    ( nurl_println `click to fly: mouse to look, W A S D to go, Space and C up and down, Shift fast` )
    ^ ( http_app_listen a host port )
}
