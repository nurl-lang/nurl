// json_events — a JSON document parsed, queried, edited and written back.
//
// Parses the events, sums the scores of the active users, marks every
// purchase, and writes the whole document out again.
// Usage: json_events <events.json> <out.json>
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/ext/json.nu`

@ main → i {
    : String text ?? ( read_file ( nurl_argv_get 1 ) ) { T x → x F _ → { ( nurl_println `cannot read` ) ^ 1 } }
    : Json doc ?? ( json_parse ( string_data text ) ) { T j → j F _ → { ( nurl_println `bad json` ) ^ 1 } }
    : ~ f score 0.0
    : ~ i active 0
    : ~ i tags 0
    : ~ i adults 0
    : Json out ( json_arr_new )
    ?? ( json_obj_get doc `events` ) {
        F → { ^ 1 }
        T events → {
            : i n ( json_arr_len events )
            : ~ i k 0
            ~ < k n {
                ?? ( json_arr_get events k ) {
                    F → {}
                    T e → {
                        ?? ( json_obj_get e `active` ) {
                            T a → { ? ( json_as_bool a ) {
                                    = active + active 1
                                    ?? ( json_obj_get e `score` ) {
                                        T x → { ?? ( json_num_as_f x ) { T v → { = score + score v } F → {} } }
                                        F → {}
                                    }
                                } {} }
                            F → {}
                        }
                        ?? ( json_get e `user.age` ) { T a → { ? >= ( json_as_int a ) 40 { = adults + adults 1 } {} } F → {} }
                        ?? ( json_obj_get e `tags` ) { T a → { = tags + tags ( json_arr_len a ) } F → {} }
                        ?? ( json_obj_get e `type` ) {
                            T y → { ? != 0 ( nurl_str_eq ( json_as_str y ) `purchase` ) {
                                    : Json copy ( json_clone e )
                                    ( json_obj_set copy `flag` ( json_bool T ) )
                                    ( json_arr_push out copy )
                                } {} }
                            F → {}
                        }
                    }
                }
                = k + k 1
            }
        }
    }
    : String written ( json_stringify doc )
    : String kept ( json_stringify out )
    ( string_append written kept )
    ?? ( write_file ( nurl_argv_get 2 ) ( string_data written ) ) { T _ → {} F _ → { ^ 1 } }
    ( nurl_print `active=` ) ( nurl_print_int active )
    ( nurl_print ` adults=` ) ( nurl_print_int adults )
    ( nurl_print ` tags=` ) ( nurl_print_int tags )
    ( nurl_print ` purchases=` ) ( nurl_print_int ( json_arr_len out ) )
    ( nurl_print ` score=` ) ( nurl_println_int # i score )
    ^ 0
}
