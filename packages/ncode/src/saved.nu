// saved.nu — conversations kept on disk, to be taken up again
// (--continue, --resume ID; --sessions lists them).
//
// After every turn main.nu hands the conversation here, and it goes to
// `<config dir>/ncode/sessions/` as two files. Both are written
// atomically and readable by the user only (write_file_private): the
// meta file holds a /remote session's secret.
//
//   <id>.json       {version, summary, compressed, prompt_tokens,
//                    completion_tokens, messages: [...]}: the
//                    conversation without its system prompt, which is
//                    made anew when it is taken up (a compression's
//                    summary goes back into it)
//   <id>.meta.json  {version, id, cwd, model, title, created, updated,
//                    messages, remote?: {url, id, secret, link}}: small,
//                    what --sessions and --continue read
//
// An id is the local time the conversation began and four hex digits,
// 20261204-183012-a1b2. A conversation keeps its id when it is taken up
// again; /clear starts a new one.
//
//   ( saved_dir )                            → String  "" when the system names no config directory
//   ( saved_new_id )                         → String
//   ( saved_id_ok s id )                     → b       an id's shape (no path in it)
//   ( saved_write s id Json meta Json conv ) → String  "" saved, else why not
//   ( saved_list s cwd )                     → ( Vec Json )  the metas, newest first ("" cwd: all)
//   ( saved_meta s id )                      → ?Json
//   ( saved_conv s id )                      → ?Json
//   ( saved_str Json o s key )               → String  ( saved_int Json o s key ) → i
//   ( saved_title s text )                   → String  a first line, cut short

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/std/time.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/ext/json.nu`
$ `stdlib/ext/uuid.nu`

: i SAVED_TITLE_MAX 72  // a title's bytes at most

@ saved_dir → String {
    : String cdir ( env_config_dir )
    ? == ( string_len cdir ) 0 { ^ cdir } {}
    ^ ( path_join ( string_data cdir ) `ncode/sessions` )
}

@ saved_new_id → String {
    : String id ( time_format ( time_now_local ) `%Y%m%d-%H%M%S-` )
    : String u ( uuid_v4 )
    ( string_push_str id ( string_data ( string_substr u 0 4 ) ) )
    ^ id
}

// Digits, a to f and '-', 1 to 64 of them: what saved_new_id makes, and
// nothing that could name another file.
@ saved_id_ok s id → b {
    : i n ( nurl_str_len id )
    ? | == n 0 > n 64 { ^ F } {}
    : String t ( string_from id )
    : ~ i k 0
    ~ < k n {
        : i c ( string_get t k )
        ? | | & >= c 48 <= c 57 & >= c 97 <= c 102 == c 45 {} { ^ F }
        = k + k 1
    }
    ^ T
}

@ __saved_file s id s ext → String {
    : String name ( string_from id )
    ( string_push_str name ext )
    ^ ( path_join ( string_data ( saved_dir ) ) ( string_data name ) )
}

@ saved_write s id Json meta Json conv → String {
    : String dir ( saved_dir )
    ? == ( string_len dir ) 0 { ^ ( string_from `the system names no config directory` ) } {}
    ?? ( dir_create_all ( string_data dir ) ) {
        T _ → {}
        F _ → {
            : String m ( string_from `cannot create ` )
            ( string_push_str m ( string_data dir ) )
            ^ m
        }
    }
    // the conversation first: a meta file always names one that is there
    : String cf ( __saved_file id `.json` )
    : String mf ( __saved_file id `.meta.json` )
    ?? ( write_file_private ( string_data cf ) ( string_data ( json_stringify conv ) ) ) {
        T _ → {}
        F _ → {
            : String m ( string_from `cannot write ` )
            ( string_push_str m ( string_data cf ) )
            ^ m
        }
    }
    ?? ( write_file_private ( string_data mf ) ( string_data ( json_stringify meta ) ) ) {
        T _ → {}
        F _ → {
            : String m ( string_from `cannot write ` )
            ( string_push_str m ( string_data mf ) )
            ^ m
        }
    }
    ^ ( string_new )
}

@ __saved_read s file → ?Json {
    ?? ( read_file file ) {
        T text → {
            ?? ( json_parse ( string_data text ) ) {
                T j → { ? ( json_is_obj j ) { ^ @ ?Json { T j } } {} }
                F _ → {}
            }
        }
        F _ → {}
    }
    ^ @ ?Json { F }
}

@ saved_str Json o s key → String {
    ?? ( json_obj_get o key ) {
        T v → { ? ( json_is_str v ) { ^ ( string_from ( json_str_data v ) ) } {} }
        F → {}
    }
    ^ ( string_new )
}

@ saved_int Json o s key → i {
    ?? ( json_obj_get o key ) { T v → { ^ ( json_as_int v ) } F → {} }
    ^ 0
}

@ saved_meta s id → ?Json {
    ? ( saved_id_ok id ) {} { ^ @ ?Json { F } }
    ^ ( __saved_read ( string_data ( __saved_file id `.meta.json` ) ) )
}

@ saved_conv s id → ?Json {
    ? ( saved_id_ok id ) {} { ^ @ ?Json { F } }
    ^ ( __saved_read ( string_data ( __saved_file id `.json` ) ) )
}

// Where `m` goes in `out`, newest first.
@ __saved_place ( Vec Json ) out i up → i {
    : ~ i at 0
    ~ < at ( vec_len [Json] out ) {
        ? < ( saved_int ( vec_at [Json] out at ) `updated` ) up { ^ at } {}
        = at + at 1
    }
    ^ at
}

@ saved_list s cwd → ( Vec Json ) {
    : ~ ( Vec Json ) out ( vec_new [Json] )
    : String dir ( saved_dir )
    ? == ( string_len dir ) 0 { ^ out } {}
    ?? ( dir_list ( string_data dir ) ) {
        T names → {
            : ~ i k 0
            ~ < k ( vec_len [String] names ) {
                : String nm ( vec_at [String] names k )
                ? ( string_ends_with nm `.meta.json` ) {
                    ?? ( __saved_read ( string_data ( path_join ( string_data dir ) ( string_data nm ) ) ) ) {
                        T m → {
                            : String mc ( saved_str m `cwd` )
                            ? | == ( nurl_str_len cwd ) 0 != 0 ( nurl_str_eq ( string_data mc ) cwd ) {
                                : i at ( __saved_place out ( saved_int m `updated` ) )
                                : b _i ( vec_insert [Json] out at m )
                            } {}
                        }
                        F → {}
                    }
                } {}
                = k + k 1
            }
        }
        F _ → {}
    }
    ^ out
}

// The first line of `text`, trimmed and cut at SAVED_TITLE_MAX bytes on a
// character's boundary ("…" added when cut).
@ saved_title s text → String {
    : String t ( string_trim ( string_from text ) )
    : ~ i n ( string_len t )
    ?? ( string_index_of t `\n` ) { T nl → { = n nl } F → {} }
    : ~ b cut F
    ? > n SAVED_TITLE_MAX {
        = n SAVED_TITLE_MAX
        // back to a lead byte: never half a character
        ~ & > n 0 == & ( string_get t n ) 192 128 { = n - n 1 }
        = cut T
    } {}
    : String out ( string_trim ( string_substr t 0 n ) )
    ? cut { ( string_push_str out `…` ) } {}
    ^ out
}
