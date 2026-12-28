// http_loop — an HTTP/1.1 JSON service and one keep-alive client, in one
// process over loopback: 20 000 requests, each routed and answered with a
// JSON body built per request.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/ext/json.nu`
$ `stdlib/ext/http_full.nu`

@ item_handler HttpRequest req Params params → HttpResponse {
    : i id ?? ( params_get params `id` ) { T v → ( nurl_str_to_int ( string_data v ) ) F → 0 }
    : Json j ( json_obj_new )
    ( json_obj_set j `id` ( json_int id ) )
    ( json_obj_set j `name` ( json_str_lit `widget` ) )
    ( json_obj_set j `price` ( json_float / # f id 4.0 ) )
    ( json_obj_set j `in_stock` ( json_bool == 0 & id 1 ) )
    ^ ( response_json 200 j )
}

@ service → ( @ HttpResponse HttpRequest ) {
    : Router r ( router_new )
    ( router_get r `/` \ HttpRequest req Params params → HttpResponse { ^ ( response_text 200 `home` ) } )
    ( router_get r `/items/:id` \ HttpRequest req Params params → HttpResponse { ^ ( item_handler req params ) } )
    ^ \ HttpRequest req → HttpResponse { ^ ( router_handle r req ) }
}

// One request on `c`; the bytes of the answer (head and body).
@ ask TcpConn c ( Vec u ) buf i id → i {
    : String q ( string_from `GET /items/` )
    ( string_push_int q id )
    ( string_push_str q ` HTTP/1.1\r\nHost: localhost\r\nAccept: application/json\r\nUser-Agent: bench\r\n\r\n` )
    ?? ( tcp_write_str c ( string_data q ) ) { T _ → {} F _ → { ^ -1 } }
    ( vec_clear [u] buf )
    : ~ i want 0
    ~ | == want 0 < ( vec_len [u] buf ) want {
        ?? ( tcp_read_into c buf 4096 ) { T n → { ? <= n 0 { ^ -1 } {} } F _ → { ^ -1 } }
        ? == want 0 {
            : String t ( bytes_to_str buf )
            : i head ( nurl_str_find ( string_data t ) `\r\n\r\n` )
            ? >= head 0 {
                : i cl ( nurl_str_find ( string_data t ) `Content-Length: ` )
                ? < cl 0 { ^ -1 } {}
                : ( Slice u ) all ( string_bytes t )
                : ~ i n 0
                : ~ i p + cl 16
                ~ & >= ( slice_byte all p ) 48 <= ( slice_byte all p ) 57 {
                    = n + * n 10 - ( slice_byte all p ) 48
                    = p + p 1
                }
                = want + + head 4 n
            } {}
        } {}
    }
    ^ want
}

@ main → i {
    ( runtime_init 1 )
    : ~ i code 1
    ?? ( tcp_listen `127.0.0.1` 0 ) {
        F _ → { ( nurl_println `cannot listen` ) ^ 1 }
        T listener → {
            : i port ( tcp_local_port listener )
            : HttpServer srv ( server_new_full listener ( service ) 30000 ( server_keepalive_unlimited ) )
            : Atomic failed ( atomic_new 0 )
            : ( @ v ) client \ → v {
                : ~ i bytes 0
                : ~ i bad 0
                ?? ( tcp_connect `127.0.0.1` port ) {
                    T c → {
                        : ( Vec u ) buf ( vec_new [u] )
                        : ~ i k 0
                        ~ < k 20000 {
                            : i n ( ask c buf k )
                            ? < n 0 { = bad + bad 1 } { = bytes + bytes n }
                            = k + k 1
                        }
                        ( tcp_close_conn c )
                    }
                    F _ → { = bad 1 }
                }
                ( nurl_print `bad=` ) ( nurl_println_int bad )
                ( atomic_store failed bad )
                ( server_stop srv )
            }
            ?? ( thread_spawn client ) {
                T t → {
                    ?? ( server_run_async srv ) { T _ → { = code 0 } F _ → {} }
                    ( thread_join t )
                    ? != 0 ( atomic_load failed ) { = code 1 } {}
                }
                F _ → {}
            }
        }
    }
    ( runtime_shutdown )
    ^ code
}
