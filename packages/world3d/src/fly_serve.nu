// world3d/fly_serve.nu — serves the page that flies, and the worlds it asks for.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`
$ `deps/http/src/http.nu`
$ `asked.nu`
$ `fly_wire.nu`
$ `fly_page.nu`
$ `fly_walk.nu`
$ `fly_fallen.nu`
$ `fly_sound.nu`
$ `fly_beasts.nu`
$ `fly_kept.nu`
$ `fly_map.nu`
$ `fly_fit.nu`

// The worlds that were made last, the newest at the end, and the seeds of those that wait to be
// made, the next one first. `now`: the one that is being made (0: none), since `begun`;
// `took`: how long the last one took, ms (0: none was made yet).
: _Shelf { ( Vec i ) seeds ( Vec ( Vec u ) ) worlds ( Vec i ) awaited i now i begun i took }

// So many worlds are kept, of some 20 MB each.
: i KEPT 3

// So many may wait to be made.
: i LINE 8

@ __index_of ( Vec i ) all i x → i {
    : ~ i k 0
    ~ y all { ? == y x { ^ k } {} = k + k 1 }
    ^ -1
}

@ __page i seed → String {
    : ~ String o ( string_from ( fly_head ) )
    ( string_push_str o ( fly_shaders ) )
    ( string_push_str o `<script>const SEED = ` )
    ( string_push_int o seed )
    ( string_push_str o `;</script>` )
    ( string_push_str o ( fly_engine ) )
    ( string_push_str o ( fly_fallen ) )
    ( string_push_str o ( fly_map ) )
    ( string_push_str o ( fly_walker ) )
    ( string_push_str o ( fly_sounding ) )
    ( string_push_str o ( fly_beasts ) )
    ( string_push_str o ( fly_keeping ) )
    ( string_push_str o ( fly_fitting ) )
    ( string_push_str o `</body></html>` )
    ^ o
}

// A seed is a number from 1 on; 0 for none.
@ __seed_of HttpRequest rq → i {
    ^ ?? ( query_value ( slice_of_str ( string_data . rq query ) ) `seed` ) {
        T x → ?? ( string_to_int ( string_from_slice x 0 ( slice_len [u] x ) ) ) { T n → ? & > n 0 < n 1000000000 n 0 F _ → 0 }
        F → 0
    }
}

// Makes what is waited for, one world after the other, for ever.
@ __make_worlds GpuKit kit ( Locked _Shelf ) shelf → v {
    : b _b ( gk_bind_thread kit )
    ~ T {
        : i want ( locked_await [_Shelf i] shelf \ inout _Shelf m → ?i {
            ? == ( vec_len [i] . m awaited ) 0 { ^ @ ?i { F } } {}
            : ?i next ( vec_remove [i] . m awaited 0 )
            = . m now ?? next { T s → s F → 0 }
            = . m begun ( monotonic_ns )
            ^ next
        } )
        : ( Vec u ) made ( fly_wire ( fly_world kit ( fly_plan want ) ) )
        // (it is on the shelf before the next one begins)
        ( locked_update [_Shelf] shelf \ inout _Shelf m → v {
            = . m took / - ( monotonic_ns ) . m begun 1000000
            = . m now 0
            ( vec_push [i] . m seeds want )
            ( vec_push [( Vec u )] . m worlds made )
            ? > ( vec_len [i] . m seeds ) KEPT { : ?i _s ( vec_remove [i] . m seeds 0 ) : ?( Vec u ) _w ( vec_remove [( Vec u )] . m worlds 0 ) } {}
        } )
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
    : ( Locked _Shelf ) shelf ( locked_new [_Shelf] @ _Shelf { ( vec_new [i] ) ( vec_new [( Vec u )] ) ( vec_new [i] ) 0 0 0 } )
    // (one world at a time is made, on a thread that does nothing else: who asks for a page, or for a
    // world that is there, is answered meanwhile)
    : ( Locked _Shelf ) shelf2 ( Locked_share [_Shelf] shelf )
    ?? ( thread_spawn_owned \ → v { ( __make_worlds kit shelf2 ) } ) {
        T t → { ( thread_detach t ) }
        F _ → { ( nurl_eprintln `world3d: there is no thread to make worlds on` ) ^ 1 }
    }
    : HttpApp a ( http_app_new )
    ( http_app_get a `/` \ HttpRequest rq Params _p → HttpResponse {
        ? ( from_us rq ( string_data here ) T ) {} { ^ ( response_text 403 `not from here` ) }
        : HttpResponse r ( response_new 200 )
        ( response_set_header r `Content-Type` `text/html; charset=utf-8` )
        ( response_set_header r `Cache-Control` `no-store` )
        ( response_set_body_str r ( string_data page ) )
        ^ r
    } )
    // the world, where it is made. Else 202 at once, for no proxy waits as long as it takes: with
    // `making`, the ms since it was begun and those the last one took; `waiting` for another to
    // be made; or `none` where nobody has asked for it to be
    ( http_app_get a `/world` \ HttpRequest rq Params _p → HttpResponse {
        ? ( from_us rq ( string_data here ) F ) {} { ^ ( response_text 403 `not from here` ) }
        : i want ( __seed_of rq )
        ? == want 0 { ^ ( response_text 400 `a world has a seed from 1 to 999999999` ) } {}
        : ~ i status 202
        : ~ ( Vec u ) world ( vec_new [u] )
        : ~ String word ( string_from `none` )
        ( locked_update [_Shelf] shelf \ inout _Shelf m → v {
            : i k ( __index_of . m seeds want )
            ? >= k 0 { = status 200 = world ( mem_dup ( vec_at [( Vec u )] . m worlds k ) ) } {
                ? == . m now want {
                    = word ( string_from `making ` )
                    ( string_push_int word / - ( monotonic_ns ) . m begun 1000000 ) ( string_push_char word 32 ) ( string_push_int word . m took )
                } { ? >= ( __index_of . m awaited want ) 0 { = word ( string_from `waiting` ) } {} }
            }
        } )
        : HttpResponse r ( response_new status )
        ? == status 200 { ( response_set_body_bytes r world ) } { ( response_set_body_str r ( string_data word ) ) }
        ( response_set_header r `Content-Type` ? == status 200 `application/octet-stream` `text/plain` )
        ( response_set_header r `Cache-Control` `no-store` )
        ^ r
    } )
    // has it made when its turn comes, and answers at once
    ( http_app_get a `/make` \ HttpRequest rq Params _p → HttpResponse {
        ? ( from_us rq ( string_data here ) F ) {} { ^ ( response_text 403 `not from here` ) }
        : i want ( __seed_of rq )
        ? == want 0 { ^ ( response_text 400 `a world has a seed from 1 to 999999999` ) } {}
        ^ ?? ( locked_apply [_Shelf i] shelf \ inout _Shelf m → i {
            ? | | >= ( __index_of . m seeds want ) 0 >= ( __index_of . m awaited want ) 0 == . m now want { ^ 0 } {}
            ? >= ( vec_len [i] . m awaited ) LINE { ^ 2 } {}
            ( vec_push [i] . m awaited want )
            ^ 1
        } ) {
            0 → ( response_text 200 `known` )
            1 → ( response_text 202 `it will be made` )
            _ → ( response_text 503 `so many worlds wait to be made that there is no room for one more` )
        }
    } )
    // (nothing but the way there and back, for the page to time)
    ( http_app_get a `/ping` \ HttpRequest rq Params _p → HttpResponse {
        ? ( from_us rq ( string_data here ) F ) {} { ^ ( response_text 403 `not from here` ) }
        : HttpResponse r ( response_text 200 `.` )
        ( response_set_header r `Cache-Control` `no-store` )
        ^ r
    } )
    ( http_app_quiet a )
    // (a slow network holds one of these for as long as a world takes to go over it)
    ( http_app_workers a 16 )
    ( nurl_print `http://` ) ( nurl_print host ) ( nurl_print `:` ) ( nurl_println ( nurl_str_int port ) )
    ( nurl_println `click to fly: mouse to look, W A S D or arrows to go, Space and C or Page Up and Page Down up and down, Shift fast` )
    ^ ( http_app_listen a host port )
}
