// images.nu — images in ncode's conversation. The model is sent an image
// as an OpenAI `image_url` content part whose URL is a data: URL (base64),
// each one after a text part that names it:
//
//   [ {"type":"text","text":"[image: shot.png]"},
//     {"type":"image_url","image_url":{"url":"data:image/png;base64,…"}}, … ]
//
// Images come from three places: a file read_file is asked to read
// (main.nu: __read_image), /image PATH and --image FILE at the prompt,
// and the files a /remote session's browser sends. A server or model that
// does not take images refuses the request; every image is then replaced
// by a text part that says plainly that its pixels were not given
// (img_strip), so the model cannot answer as if it had seen one.
//
//   img_load      s path → !Img String
//   img_of        s name ( Vec u ) bytes → !Img String
//   img_content   s text ( Vec Img ) ims → Json      a user message's content
//   img_user_msg  s text ( Vec Img ) ims → Json
//   img_has       Json msg → b                       a message with an image part
//   img_strip     Json msg s why → Json              the message, its images named instead
//   img_msg_bytes Json msg → i                       its size for a token estimate

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/std/encode.nu`
$ `stdlib/ext/json.nu`

: Img {
    String name
    String mime
    ( Vec u ) bytes
}

// The most an image file may be.
: i IMG_MAX 20971520

// What an image is counted as when the context is estimated: about the
// tokens a vision model gives a large one (a token ≈ 4 bytes).
: i IMG_EST_BYTES 4096

// The image type of `b` by its first bytes: `image/png`, `image/jpeg`, or
// "" — the two kinds every server that takes images reads.
@ img_mime ( Vec u ) b → s {
    : i n ( vec_len [u] b )
    ? & >= n 8 & == ( vec_at [u] b 0 ) 137 & == ( vec_at [u] b 1 ) 80 & == ( vec_at [u] b 2 ) 78 == ( vec_at [u] b 3 ) 71 { ^ `image/png` } {}
    ? & >= n 3 & == ( vec_at [u] b 0 ) 255 & == ( vec_at [u] b 1 ) 216 == ( vec_at [u] b 2 ) 255 { ^ `image/jpeg` } {}
    ^ ``
}

// The file at `path` as an image, or why not.
@ img_load s path → !Img String {
    ?? ( read_file_bytes path ) {
        T b → {
            : String nm ( path_basename path )
            ^ ( img_of ( string_data nm ) b )
        }
        F e → {
            : String m ( string_from `cannot read ` )
            ( string_push_str m path )
            ( string_push_str m `: ` )
            ( string_push_str m ( io_err_msg e ) )
            ^ @ !Img String { F m }
        }
    }
}

// `bytes` (named `name`) as an image, or why not.
@ img_of s name ( Vec u ) bytes → !Img String {
    : s mt ( img_mime bytes )
    ? == 0 ( nurl_str_len mt ) {
        : String m ( string_from name )
        ( string_push_str m ` is not a PNG or JPEG image` )
        ^ @ !Img String { F m }
    } {}
    ? > ( vec_len [u] bytes ) IMG_MAX {
        : String m ( string_from name )
        ( string_push_str m ` is larger than 20 MiB` )
        ^ @ !Img String { F m }
    } {}
    ^ @ !Img String { T @ Img { ( string_from name ) ( string_from mt ) bytes } }
}

@ img_copy Img im → Img { ^ @ Img { ( string_clone . im name ) ( string_clone . im mime ) ( vec_clone [u] . im bytes ) } }

// The image's size, in KiB, for the user.
@ img_kib Img im → i { ^ / + ( vec_len [u] . im bytes ) 1023 1024 }

@ __img_text_part s text → Json {
    : Json p ( json_obj_new )
    ( json_obj_set p `type` ( json_str_lit `text` ) )
    ( json_obj_set p `text` ( json_str_lit text ) )
    ^ p
}

@ __img_label s name → String {
    : String t ( string_from `[image: ` )
    ( string_push_str t name )
    ( string_push_str t `]` )
    ^ t
}

// A user message's content: each image (named, then its pixels), then
// `text`.
@ img_content s text ( Vec Img ) ims → Json {
    : Json arr ( json_arr_new )
    : ~ i k 0
    ~ < k ( vec_len [Img] ims ) {
        : Img im ( vec_at [Img] ims k )
        ( json_arr_push arr ( __img_text_part ( string_data ( __img_label ( string_data . im name ) ) ) ) )
        : String url ( string_from `data:` )
        ( string_push_str url ( string_data . im mime ) )
        ( string_push_str url `;base64,` )
        ( string_push_str url ( string_data ( b64_encode_vec . im bytes ) ) )
        : Json iu ( json_obj_new )
        ( json_obj_set iu `url` ( json_str_lit ( string_data url ) ) )
        : Json p ( json_obj_new )
        ( json_obj_set p `type` ( json_str_lit `image_url` ) )
        ( json_obj_set p `image_url` iu )
        ( json_arr_push arr p )
        = k + k 1
    }
    ? > ( nurl_str_len text ) 0 { ( json_arr_push arr ( __img_text_part text ) ) } {}
    ^ arr
}

@ img_user_msg s text ( Vec Img ) ims → Json {
    : Json m ( json_obj_new )
    ( json_obj_set m `role` ( json_str_lit `user` ) )
    ? == 0 ( vec_len [Img] ims ) { ( json_obj_set m `content` ( json_str_lit text ) ) } { ( json_obj_set m `content` ( img_content text ims ) ) }
    ^ m
}

@ __img_is_part Json p → b {
    ?? ( json_obj_get p `type` ) {
        T t → { ? ( json_is_str t ) { ^ != 0 ( nurl_str_eq ( json_str_data t ) `image_url` ) } {} }
        F → {}
    }
    ^ F
}

// T when `msg`'s content holds an image.
@ img_has Json msg → b {
    ?? ( json_obj_get msg `content` ) {
        T c → {
            ? ( json_is_arr c ) {
                : ~ i k 0
                ~ < k ( json_arr_len c ) {
                    ?? ( json_arr_get c k ) { T p → { ? ( __img_is_part p ) { ^ T } {} } F → {} }
                    = k + k 1
                }
            } {}
        }
        F → {}
    }
    ^ F
}

// `msg` with each image part replaced by a text part saying that the
// image's pixels were not given to the model (`why`); any other message
// as it is (a copy).
@ img_strip Json msg s why → Json {
    : Json m ( json_clone msg )
    ?? ( json_obj_get msg `content` ) {
        T c → {
            ? ( json_is_arr c ) {
                : Json arr ( json_arr_new )
                : ~ i k 0
                ~ < k ( json_arr_len c ) {
                    ?? ( json_arr_get c k ) {
                        T p → {
                            ? ( __img_is_part p ) {
                                : String t ( string_from `(this image's pixels were not given to you: ` )
                                ( string_push_str t why )
                                ( string_push_str t ` — you cannot see it; say so rather than guess what it shows)` )
                                ( json_arr_push arr ( __img_text_part ( string_data t ) ) )
                            } { ( json_arr_push arr ( json_clone p ) ) }
                        }
                        F → {}
                    }
                    = k + k 1
                }
                ( json_obj_set m `content` arr )
            } {}
        }
        F → {}
    }
    ^ m
}

// `msg`'s size as JSON, each image counted as IMG_EST_BYTES rather than
// its base64.
@ img_msg_bytes Json msg → i {
    ? ( img_has msg ) {} { ^ ( string_len ( json_stringify msg ) ) }
    : ~ i n 64
    ?? ( json_obj_get msg `content` ) {
        T c → {
            : ~ i k 0
            ~ < k ( json_arr_len c ) {
                ?? ( json_arr_get c k ) {
                    T p → {
                        ? ( __img_is_part p ) { = n + n IMG_EST_BYTES } { = n + n ( string_len ( json_stringify p ) ) }
                    }
                    F → {}
                }
                = k + k 1
            }
        }
        F → {}
    }
    ^ n
}

// The text of `msg`'s content: a string's, or its text parts' joined.
@ img_msg_text Json msg → String {
    : ~ String out ( string_new )
    ?? ( json_obj_get msg `content` ) {
        T c → {
            ? ( json_is_str c ) { = out ( string_from ( json_str_data c ) ) } {}
            ? ( json_is_arr c ) {
                : ~ i k 0
                ~ < k ( json_arr_len c ) {
                    ?? ( json_arr_get c k ) {
                        T p → {
                            ?? ( json_obj_get p `text` ) {
                                T t → {
                                    ? ( json_is_str t ) {
                                        ? > ( string_len out ) 0 { ( string_push_str out `\n` ) } {}
                                        ( string_push_str out ( json_str_data t ) )
                                    } {}
                                }
                                F → {}
                            }
                        }
                        F → {}
                    }
                    = k + k 1
                }
            } {}
        }
        F → {}
    }
    ^ out
}
