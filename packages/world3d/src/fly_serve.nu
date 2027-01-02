// world3d/fly_serve.nu — serves the page that flies, and the worlds it asks for.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`
$ `stdlib/ext/env.nu`
$ `deps/http/src/http.nu`
$ `asked.nu`
$ `mapped.nu`
$ `fly_wire.nu`
$ `fly_page.nu`
$ `fly_walk.nu`
$ `fly_fallen.nu`
$ `fly_sound.nu`
$ `fly_beasts.nu`
$ `fly_kept.nu`
$ `fly_map.nu`
$ `fly_hold.nu`
$ `fly_tale.nu`
$ `fly_fit.nu`

// The worlds that were made last, the newest at the end, and the seeds of those that wait to be
// made, the next one first. `now`: the one that is being made (0: none), since `begun`;
// `took`: how long the last one took, ms (0: none was made yet). `broken`: those whose map could not be read.
: _Shelf { ( Vec i ) seeds ( Vec ( Vec u ) ) worlds ( Vec i ) awaited ( Vec i ) broken i now i begun i took }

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
    ( string_push_str o ( fly_holding ) )
    ( string_push_str o ( fly_telling ) )
    ( string_push_str o ( fly_keeping ) )
    ( string_push_str o ( fly_fitting ) )
    ( string_push_str o `</body></html>` )
    ^ o
}

// A seed is a number from 1 on, or the number of a map; 0 for none.
@ __seed_of HttpRequest rq → i {
    ^ ?? ( query_value ( slice_of_str ( string_data . rq query ) ) `seed` ) {
        T x → ?? ( string_to_int ( string_from_slice x 0 ( slice_len [u] x ) ) ) { T n → ? & > n 0 | < n 1000000000 & >= n FIRST_MAP < n 9007199254740992 n 0 F _ → 0 }
        F → 0
    }
}

// Makes what is waited for, one world after the other, for ever.
// Was it found that there is no such world to be made? Told once: who asks again has it tried again, for a file that could
// not be read may be there by then.
@ __forgotten inout _Shelf m i want → b {
    : i k ( __index_of . m broken want )
    ? < k 0 { ^ F } {}
    : ?i _was ( vec_remove [i] . m broken k )
    ^ T
}

@ __make_worlds GpuKit kit ( Locked _Shelf ) shelf String maps → v {
    : b _b ( gk_bind_thread kit )
    ~ T {
        : i want ( locked_await [_Shelf i] shelf \ inout _Shelf m → ?i {
            ? == ( vec_len [i] . m awaited ) 0 { ^ @ ?i { F } } {}
            : ?i next ( vec_remove [i] . m awaited 0 )
            = . m now ?? next { T s → s F → 0 }
            = . m begun ( monotonic_ns )
            ^ next
        } )
        : ?( Vec u ) made ? < want FIRST_MAP @ ?( Vec u ) { T ( fly_wire ( fly_world kit ( fly_plan want ) ) ) } ?? ( map_kept ( string_data maps ) want ) { T kept → @ ?( Vec u ) { T ( fly_wire ( fly_mapped kit want kept ) ) } F → @ ?( Vec u ) { F } }
        // (it is on the shelf before the next one begins)
        ( locked_update [_Shelf] shelf \ inout _Shelf m → v {
            = . m took / - ( monotonic_ns ) . m begun 1000000
            = . m now 0
            ?? made {
                T world → { ( vec_push [i] . m seeds want ) ( vec_push [( Vec u )] . m worlds world ) }
                F → { ( vec_push [i] . m broken want ) ? > ( vec_len [i] . m broken ) 100 { : ?i _b2 ( vec_remove [i] . m broken 0 ) } {} }
            }
            ? > ( vec_len [i] . m seeds ) KEPT { : ?i _s ( vec_remove [i] . m seeds 0 ) : ?( Vec u ) _w ( vec_remove [( Vec u )] . m worlds 0 ) } {}
        } )
    }
}

// Where maps are kept: where one is told to, or with the user's other data.
@ __maps_dir s told → String {
    ? > ( nurl_str_len told ) 0 { ^ ( string_from told ) } {}
    ?? ( env_get `XDG_DATA_HOME` ) { T data → { ? > ( string_len data ) 0 { : ~ String o ( string_clone data ) ( string_push_str o `/world3d/maps` ) ^ o } {} } F → {} }
    : ~ String o ?? ( env_get `HOME` ) { T home → ( string_clone home ) F → ( string_from `.` ) }
    ( string_push_str o `/.local/share/world3d/maps` )
    ^ o
}

// Serve worlds on `host` and `port` until interrupted; the page begins with the world
// of `seed`, or with any where that is 0. `names`: other names it is asked for by, with
// commas between them.
@ fly_serve i seed s host i port s names s maps_in → i {
    : String maps ( __maps_dir maps_in )
    : GpuKit kit ( gk_open_best )
    ? ( gk_ok kit ) {} { ( nurl_eprintln `world3d: no graphics card, and no C++ compiler to do without one` ) ^ 1 }
    : String page ( __page seed )
    : String here ( asked_names host names )
    : ( Locked _Shelf ) shelf ( locked_new [_Shelf] @ _Shelf { ( vec_new [i] ) ( vec_new [( Vec u )] ) ( vec_new [i] ) ( vec_new [i] ) 0 0 0 } )
    // (one world at a time is made, on a thread that does nothing else: who asks for a page, or for a
    // world that is there, is answered meanwhile)
    : ( Locked _Shelf ) shelf2 ( Locked_share [_Shelf] shelf )
    : String maps2 ( string_clone maps )
    ?? ( thread_spawn_owned \ → v { ( __make_worlds kit shelf2 maps2 ) } ) {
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
            ? >= k 0 { = status 200 = world ( mem_dup ( vec_at [( Vec u )] . m worlds k ) ) } { ? ( __forgotten m want ) { = status 422 = word ( string_from `the map of this world cannot be read any more` ) } {
                    ? == . m now want {
                        = word ( string_from `making ` )
                        ( string_push_int word / - ( monotonic_ns ) . m begun 1000000 ) ( string_push_char word 32 ) ( string_push_int word . m took )
                    } { ? >= ( __index_of . m awaited want ) 0 { = word ( string_from `waiting` ) } {} }
                } }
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
        ? & >= want FIRST_MAP ! ( map_is_kept ( string_data maps ) want ) { ^ ( response_text 404 `there is no map of that number here` ) } {}
        ^ ?? ( locked_apply [_Shelf i] shelf \ inout _Shelf m → i {
            ? | | >= ( __index_of . m seeds want ) 0 >= ( __index_of . m awaited want ) 0 == . m now want { ^ 0 } {}
            ? >= ( vec_len [i] . m awaited ) LINE { ^ 2 } {}
            : b _again ( __forgotten m want )
            ( vec_push [i] . m awaited want )
            ^ 1
        } ) {
            0 → ( response_text 200 `known` )
            1 → ( response_text 202 `it will be made` )
            _ → ( response_text 503 `so many worlds wait to be made that there is no room for one more` )
        }
    } )
    // a map that somebody brings: `m` metres to a dot of it, where that is known, and where it is `from`; the answer is the
    // number of its world
    : ( Locked i ) one ( locked_new [i] 0 )
    ( http_app_body_max a + MAP_BYTES 1000 )
    ( http_app_post a `/map` \ HttpRequest rq Params _p → HttpResponse {
        ? ( from_us rq ( string_data here ) F ) {} { ^ ( response_text 403 `not from here` ) }
        : f metre ?? ( query_value ( slice_of_str ( string_data . rq query ) ) `m` ) { T x → ?? ( string_to_float ( string_from_slice x 0 ( slice_len [u] x ) ) ) { T v → ? & > v 0.0 < v 100.0 v 0.0 F _ → 0.0 } F → 0.0 }
        : String from ?? ( header_get . rq headers `X-Map-From` ) { T w → ( string_clone w ) F → ( string_new ) }
        // (one at a time, for a picture takes some room to be read)
        : ~ ? i took @ ?i { F }
        : ~ String why ( string_new )
        ( locked_update [i] one \ inout i count → v {
            = count + count 1
            ?? ( map_keep ( string_data maps ) . rq body metre ( string_data from ) ) { T id → { = took @ ?i { T id } } F w → { = why w } }
        } )
        ^ ?? took { T id → ( response_text 200 ( nurl_str_int id ) ) F → ( response_text 422 ( string_data why ) ) }
    } )
    // the hand that holds the compass, made for who takes it out first
    : ( Locked ( Vec u ) ) hand ( locked_new [( Vec u )] ( vec_new [u] ) )
    ( http_app_get a `/hand` \ HttpRequest rq Params _p → HttpResponse {
        ? ( from_us rq ( string_data here ) F ) {} { ^ ( response_text 403 `not from here` ) }
        : ~ ( Vec u ) bytes ( vec_new [u] )
        ( locked_update [( Vec u )] hand \ inout ( Vec u ) m → v {
            ? == ( vec_len [u] m ) 0 { = m ( hand_bytes ) } {}
            = bytes ( mem_dup m )
        } )
        : HttpResponse r ( response_new 200 )
        ( response_set_body_bytes r bytes )
        ( response_set_header r `Content-Type` `application/octet-stream` )
        ( response_set_header r `Cache-Control` `max-age=3600` )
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
    // (a slow network holds one of these for as long as a world takes to go over it)
    ( http_app_workers a 16 )
    ( nurl_print `http://` ) ( nurl_print host ) ( nurl_print `:` ) ( nurl_println ( nurl_str_int port ) )
    ( nurl_println `click to fly: mouse to look, W A S D or arrows to go, Space and C or Page Up and Page Down up and down, Shift fast` )
    ^ ( http_app_listen a host port )
}
