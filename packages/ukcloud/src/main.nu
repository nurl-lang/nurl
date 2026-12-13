// packages/ukcloud/src/main.nu — run a NURL unikernel on Unikraft Cloud.
//
// The image `unikernel/build_unikernel.sh` writes is a PVH kernel, and
// Unikraft Cloud boots exactly that: what it wants in its registry is
// the kernel itself, in an OCI image whose one layer holds it at
// `unikraft/bin/kernel`. No Dockerfile, no root filesystem, no Docker:
// this program makes that image from the ELF, pushes it over the OCI
// distribution API, and starts it through the platform's REST API.
//
//   ukcloud push   IMAGE.elf NAME[:TAG]
//   ukcloud deploy IMAGE.elf NAME [--memory MB] [--port P:DEST]
//                  [--env K=V]… [-- ARG…]
//   ukcloud logs   NAME
//   ukcloud ls
//   ukcloud rm     NAME
//   ukcloud rmi    NAME[:TAG]
//
// Credentials: UKC_TOKEN (or UNIKRAFT_API_TOKEN), the API token the
// console issues; UKC_METRO picks the metro (default `fra`). The token
// is sent to the platform's API and registry and nowhere else.
//
// What the guest needs from the platform — the boot-timer byte, the
// port notes its edge routes by, the command-line spelling — lives in
// the unikernel itself (unikernel/README.md, "Unikraft Cloud"); this is
// only the delivery.

$ `stdlib/std/args.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/encode.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hash_sha256.nu`
$ `stdlib/std/time.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/ext/http.nu`
$ `stdlib/ext/json.nu`
$ `stdlib/ext/tar.nu`

@ __die s msg → v {
    ( nurl_eprint `ukcloud: ` )
    ( nurl_eprint msg )
    ( nurl_eprint `\n` )
}

// ── configuration ──────────────────────────────────────────────────

@ __token → String {
    ?? ( env_get `UKC_TOKEN` ) { T t → { ? > ( string_len t ) 0 { ^ t } {} } F → {} }
    ?? ( env_get `UNIKRAFT_API_TOKEN` ) { T t → { ^ t } F → {} }
    ^ ( string_new )
}

@ __metro → String {
    ?? ( env_get `UKC_METRO` ) { T m → { ? > ( string_len m ) 0 { ^ m } {} } F → {} }
    ^ ( string_from `fra` )
}

@ __api_url s path → String {
    : String u ( string_from `https://api.` )
    : String m ( __metro )
    ( string_push_str u ( string_data m ) )
    ( string_push_str u `.unikraft.cloud/v1/` )
    ( string_push_str u path )
    ^ u
}

@ __registry → s { ^ `https://index.unikraft.io` }

// A name the registry and the API both take as it is: lower-case
// letters, digits, `-`, `_`, `.` — so nothing in it needs escaping in a
// URL, a JSON string or an annotation.
@ __name_ok s name → b {
    : i n ( nurl_str_len name )
    ? | == n 0 > n 63 { ^ F } {}
    : ( Slice u ) v ( slice_of_str name )
    : ~ i k 0
    ~ < k n {
        : i c ( slice_byte v k )
        : b ok | | | & >= c 97 <= c 122 & >= c 48 <= c 57 == c 45 | == c 95 == c 46
        ? ! ok { ^ F } {}
        = k + k 1
    }
    ^ T
}

// ── HTTP ───────────────────────────────────────────────────────────

@ __auth_blob s scheme String token s extra → String {
    : String hb ( string_from `Authorization: ` )
    ( string_push_str hb scheme )
    ( string_push_str hb ` ` )
    ( string_push_str hb ( string_data token ) )
    ( string_push_str hb `\r\n` )
    ( string_push_str hb extra )
    ^ hb
}

@ __lower i c → i { ^ ? & >= c 65 <= c 90 + c 32 c }

@ __ieq s a s b → b {
    : i n ( nurl_str_len a )
    ? != n ( nurl_str_len b ) { ^ F } {}
    : ( Slice u ) av ( slice_of_str a )
    : ( Slice u ) bv ( slice_of_str b )
    : ~ i k 0
    ~ < k n {
        ? != ( __lower ( slice_byte av k ) ) ( __lower ( slice_byte bv k ) ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

@ __header Response r s name → String {
    : i n ( http_header_count r )
    : ~ i k 0
    ~ < k n {
        ? ( __ieq ( http_header_name r k ) name ) { ^ ( string_from ( http_header_value r k ) ) } {}
        = k + k 1
    }
    ^ ( string_new )
}

@ __no_redirects → HttpOptions {
    : HttpOptions o ( http_options_default )
    = . o follow_redirects 0
    = . o timeout_ms 60000
    = . o user_agent `nurl-ukcloud/0.1`
    ^ o
}

// One API call: the platform answers JSON with "status" "success" or
// an "errors"/"message" body, whatever the HTTP status.
@ __api s method s path s body → !Json String {
    : String tok ( __token )
    : String hb ( __auth_blob `Bearer` tok `Content-Type: application/json\r\n` )
    : String url ( __api_url path )
    ?? ( http_request_with_opts method ( string_data url ) body ( string_data hb ) ( __no_redirects ) ) {
        F e → {
            : String m ( string_from `the API did not answer: ` )
            ( string_push_str m ( http_err_name e ) )
            ^ @ !Json String { F m }
        }
        T r → {
            ?? ( json_parse_bytes ( http_body_bytes r ) ) {
                F _je → {
                    : String m ( string_from `the API answered HTTP ` )
                    ( string_push_int m ( http_status r ) )
                    ( string_push_str m ` with a body that is not JSON` )
                    ^ @ !Json String { F m }
                }
                T j → {
                    : ~ b ok F
                    ?? ( json_get j `status` ) { T st → { = ok ( nurl_str_eq ( json_as_str st ) `success` ) } F → {} }
                    ? ok { ^ @ !Json String { T j } } {}
                    : String m ( string_from `the API refused: ` )
                    ?? ( json_get j `message` ) {
                        T mm → { ( string_push_str m ( json_as_str mm ) ) }
                        F → {
                            : String all ( json_stringify j )
                            ( string_push_str m ( string_data all ) )
                        }
                    }
                    ^ @ !Json String { F m }
                }
            }
        }
    }
}

// The registry namespace this token pushes to: the account's name.
@ __namespace → !String String {
    ?? ( __api `GET` `users` `` ) {
        F e → { ^ @ !String String { F e } }
        T j → {
            ?? ( json_get j `data.users.0.name` ) {
                T n → { ^ @ !String String { T ( string_from ( json_as_str n ) ) } }
                F → { ^ @ !String String { F ( string_from `the account has no name` ) } }
            }
        }
    }
}

// ── registry ───────────────────────────────────────────────────────

// A bearer token for one repository, from the registry's token service,
// presenting the API token as the Basic credential (it is already the
// base64 of the robot account's user:secret).
@ __reg_token s repo → !String String {
    : String tok ( __token )
    : String hb ( __auth_blob `Basic` tok `` )
    : String url ( string_from ( __registry ) )
    ( string_push_str url `/service/token?service=harbor-registry&scope=repository:` )
    ( string_push_str url repo )
    ( string_push_str url `:pull,push,delete` )
    ?? ( http_request_with_opts `GET` ( string_data url ) `` ( string_data hb ) ( __no_redirects ) ) {
        F e → {
            : String m ( string_from `the registry did not answer: ` )
            ( string_push_str m ( http_err_name e ) )
            ^ @ !String String { F m }
        }
        T r → {
            ?? ( json_parse_bytes ( http_body_bytes r ) ) {
                T j → {
                    ?? ( json_get j `token` ) {
                        T t → { ^ @ !String String { T ( string_from ( json_as_str t ) ) } }
                        F → {}
                    }
                }
                F _je → {}
            }
            : String m ( string_from `the registry refused a token (HTTP ` )
            ( string_push_int m ( http_status r ) )
            ( string_push_str m `)` )
            ^ @ !String String { F m }
        }
    }
}

@ __digest ( Vec u ) data → String {
    : String d ( string_from `sha256:` )
    : String hx ( bytes_to_hex ( sha256_pure data ) )
    ( string_push_str d ( string_data hx ) )
    ^ d
}

@ __reg_url s repo s kind s ref → String {
    : String u ( string_from ( __registry ) )
    ( string_push_str u `/v2/` )
    ( string_push_str u repo )
    ( string_push_str u `/` )
    ( string_push_str u kind )
    ( string_push_str u `/` )
    ( string_push_str u ref )
    ^ u
}

// Put one blob, unless the registry has it. Asking is a GET that does
// not follow: the registry answers a blob it holds with a redirect to
// its storage, and the bytes are not wanted, only the answer.
// Three tries: an upload is a long write over one connection, and one
// that the network dropped halfway is worth starting again — the
// session is the registry's, and an abandoned one costs nothing.
@ __push_blob s repo String rt ( Vec u ) data → !String String {
    : ~ String last ( string_new )
    : ~ i attempt 0
    ~ < attempt 3 {
        ?? ( __push_blob_once repo rt data ) {
            T d → { ^ @ !String String { T d } }
            F e → { = last e }
        }
        = attempt + attempt 1
        ? < attempt 3 { ( sleep_ms * 500 attempt ) } {}
    }
    ^ @ !String String { F last }
}

@ __push_blob_once s repo String rt ( Vec u ) data → !String String {
    : String digest ( __digest data )
    : String hb ( __auth_blob `Bearer` rt `` )
    : String head_url ( __reg_url repo `blobs` ( string_data digest ) )
    ?? ( http_request_with_opts `GET` ( string_data head_url ) `` ( string_data hb ) ( __no_redirects ) ) {
        T r → {
            : i st ( http_status r )
            ? | | == st 200 == st 307 == st 302 { ^ @ !String String { T digest } } {}
        }
        F _e → {}
    }
    // Monolithic upload: open a session, PUT the whole blob into it.
    : String start ( string_from ( __registry ) )
    ( string_push_str start `/v2/` )
    ( string_push_str start repo )
    ( string_push_str start `/blobs/uploads/` )
    : ~ String loc ( string_new )
    ?? ( http_request_with_opts `POST` ( string_data start ) `` ( string_data hb ) ( __no_redirects ) ) {
        F e → {
            : String m ( string_from `upload did not start: ` )
            ( string_push_str m ( http_err_name e ) )
            ^ @ !String String { F m }
        }
        T r → {
            ? != ( http_status r ) 202 {
                : String m ( string_from `upload did not start (HTTP ` )
                ( string_push_int m ( http_status r ) )
                ( string_push_str m `)` )
                ^ @ !String String { F m }
            } {}
            = loc ( __header r `Location` )
        }
    }
    ? == ( string_len loc ) 0 { ^ @ !String String { F ( string_from `upload session has no Location` ) } } {}
    : String put_url ( string_new )
    ? == ( string_get loc 0 ) 47 { ( string_push_str put_url ( __registry ) ) } {}
    ( string_push_str put_url ( string_data loc ) )
    ?? ( string_index_of loc `?` ) { T _q → { ( string_push_str put_url `&digest=` ) } F → { ( string_push_str put_url `?digest=` ) } }
    ( string_push_str put_url ( string_data digest ) )
    : String phb ( __auth_blob `Bearer` rt `Content-Type: application/octet-stream\r\n` )
    ?? ( http_request_bytes `PUT` ( string_data put_url ) data ( string_data phb ) ) {
        F e → {
            : String m ( string_from `upload failed: ` )
            ( string_push_str m ( http_err_name e ) )
            ^ @ !String String { F m }
        }
        T r → {
            ? != ( http_status r ) 201 {
                : String m ( string_from `upload refused (HTTP ` )
                ( string_push_int m ( http_status r ) )
                ( string_push_str m `)` )
                ^ @ !String String { F m }
            } {}
        }
    }
    ^ @ !String String { T digest }
}

@ __put_manifest s repo String rt s ref s media ( Vec u ) body → !i String {
    : String ct ( string_from `Content-Type: ` )
    ( string_push_str ct media )
    ( string_push_str ct `\r\n` )
    : String hb ( __auth_blob `Bearer` rt ( string_data ct ) )
    : String url ( __reg_url repo `manifests` ref )
    ?? ( http_request_bytes `PUT` ( string_data url ) body ( string_data hb ) ) {
        F e → {
            : String m ( string_from `manifest upload failed: ` )
            ( string_push_str m ( http_err_name e ) )
            ^ @ !i String { F m }
        }
        T r → {
            ? != ( http_status r ) 201 {
                : String m ( string_from `manifest refused (HTTP ` )
                ( string_push_int m ( http_status r ) )
                ( string_push_str m `): ` )
                ( string_push_str m ( string_data ( string_from_vec ( http_body_bytes r ) ) ) )
                ^ @ !i String { F m }
            } {}
        }
    }
    ^ @ !i String { T 0 }
}

@ __bytes_of String s → ( Vec u ) {
    : ( Vec u ) v ( vec_new [u] )
    : i n ( string_len s )
    : ~ i k 0
    ~ < k n { ( vec_push [u] v # u ( string_get s k ) ) = k + k 1 }
    ^ v
}

// The image, as Unikraft's own tooling lays a kernel out: an index with
// one manifest for x86_64 on the `kraftcloud` platform, whose single
// layer is a tar holding the kernel at unikraft/bin/kernel and says so
// in an annotation. Every byte is a function of the ELF and the name,
// so pushing the same build twice uploads nothing the second time.
@ __push_image s elf_path s repo s tag → !String String {
    : ~ ( Vec u ) kernel ( vec_new [u] )
    ?? ( read_file_bytes elf_path ) {
        T b → { = kernel b }
        F _e → {
            : String m ( string_from `cannot read ` )
            ( string_push_str m elf_path )
            ^ @ !String String { F m }
        }
    }
    : ( Vec TarEntry ) ents ( vec_new [TarEntry] )
    ( vec_push [TarEntry] ents ( tar_entry_file `unikraft/bin/kernel` kernel ) )
    : ~ ( Vec u ) layer ( vec_new [u] )
    ?? ( tar_create ents ) {
        T t → { = layer t }
        F _te → { ^ @ !String String { F ( string_from `could not build the layer` ) } }
    }
    : String rt ( string_new )
    ?? ( __reg_token repo ) { T t → { ( string_push_str rt ( string_data t ) ) } F e → { ^ @ !String String { F e } } }

    : i layer_len ( vec_len [u] layer )
    : ~ String layer_digest ( string_new )
    ?? ( __push_blob repo rt layer ) { T d → { = layer_digest d } F e → { ^ @ !String String { F e } } }

    : String cfg ( string_from `{"architecture":"x86_64","os":"kraftcloud","config":{},"rootfs":{"type":"layers","diff_ids":["` )
    ( string_push_str cfg ( string_data layer_digest ) )
    ( string_push_str cfg `"]}}` )
    : ( Vec u ) cfg_b ( __bytes_of cfg )
    : i cfg_len ( vec_len [u] cfg_b )
    : ~ String cfg_digest ( string_new )
    ?? ( __push_blob repo rt cfg_b ) { T d → { = cfg_digest d } F e → { ^ @ !String String { F e } } }

    : String man ( string_from `{"schemaVersion":2,"mediaType":"application/vnd.oci.image.manifest.v1+json","config":{"mediaType":"application/vnd.oci.image.config.v1+json","digest":"` )
    ( string_push_str man ( string_data cfg_digest ) )
    ( string_push_str man `","size":` )
    ( string_push_int man cfg_len )
    ( string_push_str man `,"platform":{"architecture":"x86_64","os":"kraftcloud"}},"layers":[{"mediaType":"application/vnd.oci.image.layer.v1.tar","digest":"` )
    ( string_push_str man ( string_data layer_digest ) )
    ( string_push_str man `","size":` )
    ( string_push_int man layer_len )
    ( string_push_str man `,"annotations":{"org.unikraft.kernel.image":"/unikraft/bin/kernel"}}],"annotations":{"org.unikraft.image.name":"index.unikraft.io/` )
    ( string_push_str man repo )
    ( string_push_str man `"}}` )
    : ( Vec u ) man_b ( __bytes_of man )
    : String man_digest ( __digest man_b )
    : i man_len ( vec_len [u] man_b )
    ?? ( __put_manifest repo rt ( string_data man_digest ) `application/vnd.oci.image.manifest.v1+json` man_b ) {
        T _ok → {}
        F e → { ^ @ !String String { F e } }
    }

    : String idx ( string_from `{"schemaVersion":2,"mediaType":"application/vnd.oci.image.index.v1+json","manifests":[{"mediaType":"application/vnd.oci.image.manifest.v1+json","digest":"` )
    ( string_push_str idx ( string_data man_digest ) )
    ( string_push_str idx `","size":` )
    ( string_push_int idx man_len )
    ( string_push_str idx `,"platform":{"architecture":"x86_64","os":"kraftcloud"}}]}` )
    : ( Vec u ) idx_b ( __bytes_of idx )
    ?? ( __put_manifest repo rt tag `application/vnd.oci.image.index.v1+json` idx_b ) {
        T _ok → {}
        F e → { ^ @ !String String { F e } }
    }
    : String out ( string_from repo )
    ( string_push_str out `:` )
    ( string_push_str out tag )
    ^ @ !String String { T out }
}

// NAME[:TAG] → the repository (namespace/NAME) and the tag.
: ImageRef {
    String repo
    String tag
}

@ __image_ref s arg → !ImageRef String {
    : String a ( string_from arg )
    : ~ String name ( string_clone a )
    : ~ String tag ( string_from `latest` )
    ?? ( string_index_of a `:` ) {
        T c → {
            = name ( string_substr a 0 c )
            = tag ( string_substr a + c 1 - - ( string_len a ) c 1 )
        }
        F → {}
    }
    ? ! ( __name_ok ( string_data name ) ) {
        ^ @ !ImageRef String { F ( string_from `a name is 1-63 of a-z 0-9 - _ .` ) }
    } {}
    ? ! ( __name_ok ( string_data tag ) ) {
        ^ @ !ImageRef String { F ( string_from `a tag is 1-63 of a-z 0-9 - _ .` ) }
    } {}
    ?? ( __namespace ) {
        F e → { ^ @ !ImageRef String { F e } }
        T ns → {
            : String repo ( string_clone ns )
            ( string_push_str repo `/` )
            ( string_push_str repo ( string_data name ) )
            ^ @ !ImageRef String { T @ ImageRef { repo tag } }
        }
    }
}

// ── commands ───────────────────────────────────────────────────────

// Refused before anything goes over the network: a file that is not an
// x86-64 ELF executable is no kernel this platform boots.
@ __elf_ok s path → b {
    ?? ( read_file_bytes path ) {
        T b → {
            ? < ( vec_len [u] b ) 64 { ^ F } {}
            : b magic & & & == # i ( vec_at [u] b 0 ) 127 == # i ( vec_at [u] b 1 ) 69 == # i ( vec_at [u] b 2 ) 76 == # i ( vec_at [u] b 3 ) 70
            // ELFCLASS64, e_machine EM_X86_64 (62)
            ^ & & magic == # i ( vec_at [u] b 4 ) 2 == # i ( vec_at [u] b 18 ) 62
        }
        F _e → { ^ F }
    }
}

@ __cmd_push s elf s name → i {
    ? ! ( __elf_ok elf ) { ( __die `not an x86-64 ELF kernel image` ) ^ 2 } {}
    ?? ( __image_ref name ) {
        F e → { ( __die ( string_data e ) ) ^ 1 }
        T ir → {
            ?? ( __push_image elf ( string_data . ir repo ) ( string_data . ir tag ) ) {
                F e → { ( __die ( string_data e ) ) ^ 1 }
                T ref → {
                    ( nurl_print ( string_data ref ) )
                    ( nurl_print `\n` )
                    ^ 0
                }
            }
        }
    }
}

// The API addresses an instance by its UUID; people address it by
// name. "" when there is no such instance.
@ __uuid_of s name → String {
    ?? ( __api `GET` `instances` `` ) {
        T j → {
            ?? ( json_get j `data.instances` ) {
                T arr → {
                    : i n ( json_arr_len arr )
                    : ~ i k 0
                    ~ < k n {
                        ?? ( json_arr_get arr k ) {
                            T inst → {
                                ?? ( json_get inst `name` ) {
                                    T v → {
                                        ? ( nurl_str_eq ( json_as_str v ) name ) {
                                            ?? ( json_get inst `uuid` ) { T u → { ^ ( string_from ( json_as_str u ) ) } F → {} }
                                        } {}
                                    }
                                    F → {}
                                }
                            }
                            F → {}
                        }
                        = k + k 1
                    }
                }
                F → {}
            }
        }
        F _e → {}
    }
    ^ ( string_new )
}

// `instances/<uuid><rest>`, or "" when NAME is no instance.
@ __instance_path s name s rest → String {
    : String u ( __uuid_of name )
    ? == ( string_len u ) 0 { ^ u } {}
    : String path ( string_from `instances/` )
    ( string_push_str path ( string_data u ) )
    ( string_push_str path rest )
    ^ path
}

@ __instance_field s name s field → String {
    : String path ( __instance_path name `` )
    ? == ( string_len path ) 0 { ^ path } {}
    ?? ( __api `GET` ( string_data path ) `` ) {
        T j → {
            : String p ( string_from `data.instances.0.` )
            ( string_push_str p field )
            ?? ( json_get j ( string_data p ) ) { T v → { ^ ( string_from ( json_as_str v ) ) } F → {} }
        }
        F _e → {}
    }
    ^ ( string_new )
}

@ __cmd_deploy ArgParser p s elf s name ( Vec String ) gargs → i {
    ? ! ( __name_ok name ) { ( __die `an instance name is 1-63 of a-z 0-9 - _ .` ) ^ 2 } {}
    ? ! ( __elf_ok elf ) { ( __die `not an x86-64 ELF kernel image` ) ^ 2 } {}
    : Json body ( json_obj_new )
    : b _a ( json_obj_set body `name` ( json_str_lit name ) )
    : String mem ( args_value_or p `memory` `128` )
    : b _c ( json_obj_set body `memory_mb` ( json_int ( nurl_str_to_int ( string_data mem ) ) ) )
    : b _d ( json_obj_set body `autostart` ( json_bool T ) )
    : Json env ( json_obj_new )
    : ( Vec String ) envs ( args_values p `env` )
    : i ne ( vec_len [String] envs )
    : ~ i k 0
    ~ < k ne {
        : String kv ( vec_at [String] envs k )
        ?? ( string_index_of kv `=` ) {
            T eq → {
                : String key ( string_substr kv 0 eq )
                : String val ( string_substr kv + eq 1 - - ( string_len kv ) eq 1 )
                : b _e ( json_obj_set env ( string_data key ) ( json_str_lit ( string_data val ) ) )
            }
            F → { ( __die `--env takes K=V` ) ^ 2 }
        }
        = k + k 1
    }
    : b _f ( json_obj_set body `env` env )
    : Json args ( json_arr_new )
    : i na ( vec_len [String] gargs )
    = k 0
    ~ < k na {
        : b _g ( json_arr_push args ( json_str_lit ( string_data ( vec_at [String] gargs k ) ) ) )
        = k + k 1
    }
    : b _h ( json_obj_set body `args` args )
    // --port PUBLIC:GUEST publishes a service. The platform's edge
    // terminates TLS on every public port (443 also speaks HTTP), so the
    // guest port receives the plaintext stream.
    : ( Vec String ) ports ( args_values p `port` )
    : i np ( vec_len [String] ports )
    ? > np 0 {
        : Json svcs ( json_arr_new )
        = k 0
        ~ < k np {
            : String pp ( vec_at [String] ports k )
            : ~ i pport 0
            : ~ i dst 0
            ?? ( string_index_of pp `:` ) {
                T c → {
                    = pport ( nurl_str_to_int ( string_data ( string_substr pp 0 c ) ) )
                    = dst ( nurl_str_to_int ( string_data ( string_substr pp + c 1 - - ( string_len pp ) c 1 ) ) )
                }
                F → { ( __die `--port takes PUBLIC:GUEST, e.g. 443:8080` ) ^ 2 }
            }
            ? | | <= pport 0 > pport 65535 | <= dst 0 > dst 65535 { ( __die `--port numbers are 1-65535` ) ^ 2 } {}
            : Json svc ( json_obj_new )
            : b _i ( json_obj_set svc `port` ( json_int pport ) )
            : b _j ( json_obj_set svc `destination_port` ( json_int dst ) )
            : Json hs ( json_arr_new )
            : b _k ( json_arr_push hs ( json_str_lit `tls` ) )
            ? == pport 443 { : b _l ( json_arr_push hs ( json_str_lit `http` ) ) } {}
            : b _m ( json_obj_set svc `handlers` hs )
            : b _n ( json_arr_push svcs svc )
            = k + k 1
        }
        : Json sg ( json_obj_new )
        : b _o ( json_obj_set sg `services` svcs )
        : b _p ( json_obj_set body `service_group` sg )
    } {}
    // Every argument is checked above; only now does anything go out.
    : ~ String ref ( string_new )
    ?? ( __image_ref name ) {
        F e → { ( __die ( string_data e ) ) ^ 1 }
        T ir → {
            ?? ( __push_image elf ( string_data . ir repo ) ( string_data . ir tag ) ) {
                F e → { ( __die ( string_data e ) ) ^ 1 }
                T r → { = ref r }
            }
        }
    }
    : b _b ( json_obj_set body `image` ( json_str_lit ( string_data ref ) ) )
    : String bs ( json_stringify body )
    ?? ( __api `POST` `instances` ( string_data bs ) ) {
        F e → { ( __die ( string_data e ) ) ^ 1 }
        T j → {
            ?? ( json_get j `data.instances.0.service_group.domains.0.fqdn` ) {
                T f → { ( nurl_print `https://` ) ( nurl_print ( json_as_str f ) ) ( nurl_print `\n` ) }
                F → {}
            }
        }
    }
    // Until it runs, or stops. A guest that runs to completion — a
    // probe, a batch job — prints its console and exits with ITS
    // status; a server comes back `running`.
    // --wait: a job, not a server — wait for it to stop (up to
    // --timeout seconds, default 300) and answer with its exit status.
    : b wait ( args_present p `wait` )
    : String tmo ( args_value_or p `timeout` ? wait `300` `30` )
    : i deadline + ( monotonic_ms ) * 1000 ( nurl_str_to_int ( string_data tmo ) )
    ~ < ( monotonic_ms ) deadline {
        : String st ( __instance_field name `state` )
        ? & ! wait != 0 ( nurl_str_eq ( string_data st ) `running` ) {
            ( nurl_print `running\n` )
            ^ 0
        } {}
        ? ( nurl_str_eq ( string_data st ) `stopped` ) {
            ?? ( __log_text name ) {
                T t → {
                    ( nurl_print ( string_data t ) )
                    ^ ( __guest_exit t )
                }
                F e → { ( __die ( string_data e ) ) ^ 1 }
            }
        } {}
        ( sleep_ms 250 )
    }
    ( __die ? wait `the instance did not stop in time` `the instance did not start in time` )
    ^ 124
}

// The console, all of it: the API hands it out in pages of at most
// 16383 bytes, base64.
@ __log_text s name → !String String {
    : String out ( string_new )
    : ~ i off 0
    ~ T {
        : String path ( __instance_path name `/log?offset=` )
        ? == ( string_len path ) 0 { ^ @ !String String { F ( string_from `no such instance` ) } } {}
        ( string_push_int path off )
        ( string_push_str path `&limit=16383` )
        ?? ( __api `GET` ( string_data path ) `` ) {
            F e → { ^ @ !String String { F e } }
            T j → {
                : ~ i end 0
                : ~ i avail 0
                ?? ( json_get j `data.instances.0.range.end` ) { T v → { = end ( json_as_int v ) } F → {} }
                ?? ( json_get j `data.instances.0.available.end` ) { T v → { = avail ( json_as_int v ) } F → {} }
                ?? ( json_get j `data.instances.0.output` ) {
                    T o → {
                        ?? ( b64_decode_vec ( json_as_str o ) ) {
                            T raw → {
                                : String chunk ( string_from_vec raw )
                                ( string_push_str out ( string_data chunk ) )
                            }
                            F _pe → {}
                        }
                    }
                    F → {}
                }
                ? | <= end off >= end avail { ^ @ !String String { T out } } {}
                = off end
            }
        }
    }
    ^ @ !String String { T out }
}

@ __cmd_logs s name → i {
    ?? ( __log_text name ) {
        F e → { ( __die ( string_data e ) ) ^ 1 }
        T t → { ( nurl_print ( string_data t ) ) ^ 0 }
    }
}

// The guest's exit status, from its console: a NURL unikernel ends with
// `[nurl-exit] N` (the platform reports no exit code of its own). 124
// when the line is not there — the same "never finished" the QEMU
// harness reports.
@ __guest_exit String log → i {
    : ~ i code 124
    : ( Vec String ) lines ( string_split log `\n` )
    : i n ( vec_len [String] lines )
    : ~ i k 0
    ~ < k n {
        : String ln ( vec_at [String] lines k )
        ?? ( string_index_of ln `[nurl-exit] ` ) {
            T at → { = code ( nurl_str_to_int ( string_data ( string_substr ln + at 12 - - ( string_len ln ) at 12 ) ) ) }
            F → {}
        }
        = k + k 1
    }
    ^ code
}

@ __cmd_ls → i {
    ?? ( __api `GET` `instances` `` ) {
        F e → { ( __die ( string_data e ) ) ^ 1 }
        T j → {
            ?? ( json_get j `data.instances` ) {
                T arr → {
                    : i n ( json_arr_len arr )
                    : ~ i k 0
                    ~ < k n {
                        ?? ( json_arr_get arr k ) {
                            T inst → {
                                ?? ( json_get inst `name` ) { T v → { ( nurl_print ( json_as_str v ) ) } F → {} }
                                ( nurl_print `\t` )
                                ?? ( json_get inst `state` ) { T v → { ( nurl_print ( json_as_str v ) ) } F → {} }
                                ( nurl_print `\n` )
                            }
                            F → {}
                        }
                        = k + k 1
                    }
                }
                F → {}
            }
            ^ 0
        }
    }
}

@ __cmd_rm s name → i {
    : String path ( __instance_path name `` )
    ? == ( string_len path ) 0 { ( __die `no such instance` ) ^ 1 } {}
    ?? ( __api `DELETE` ( string_data path ) `` ) {
        F e → { ( __die ( string_data e ) ) ^ 1 }
        T _j → { ^ 0 }
    }
}

// Delete what the tag names: the index, and the manifest under it, so
// a test leaves the registry as it found it. Blobs are the registry's
// to collect.
@ __cmd_rmi s name → i {
    ?? ( __image_ref name ) {
        F e → { ( __die ( string_data e ) ) ^ 1 }
        T ir → {
            : s repo ( string_data . ir repo )
            : String rt ( string_new )
            ?? ( __reg_token repo ) { T t → { ( string_push_str rt ( string_data t ) ) } F e → { ( __die ( string_data e ) ) ^ 1 } }
            : String hb ( __auth_blob `Bearer` rt `Accept: application/vnd.oci.image.index.v1+json\r\n` )
            : String url ( __reg_url repo `manifests` ( string_data . ir tag ) )
            ?? ( http_request_with_opts `GET` ( string_data url ) `` ( string_data hb ) ( __no_redirects ) ) {
                F e → { ( __die ( http_err_name e ) ) ^ 1 }
                T r → {
                    ? == ( http_status r ) 404 { ( __die `no such image` ) ^ 1 } {}
                    : String digest ( __header r `Docker-Content-Digest` )
                    : String del ( __reg_url repo `manifests` ( string_data digest ) )
                    ?? ( http_request_with_opts `DELETE` ( string_data del ) `` ( string_data hb ) ( __no_redirects ) ) {
                        F e → { ( __die ( http_err_name e ) ) ^ 1 }
                        T d → {
                            ? != ( http_status d ) 202 {
                                : String m ( string_from `the registry refused the delete (HTTP ` )
                                ( string_push_int m ( http_status d ) )
                                ( string_push_str m `)` )
                                ( __die ( string_data m ) )
                                ^ 1
                            } {}
                        }
                    }
                    ^ 0
                }
            }
        }
    }
}

@ __pos ( Vec String ) ps i k → s {
    ? >= k ( vec_len [String] ps ) { ^ `` } {}
    ^ ( string_data ( vec_at [String] ps k ) )
}

@ main → i {
    : ArgParser p ( args_new `ukcloud` `run a NURL unikernel on Unikraft Cloud — no Docker image` )
    ( args_flag p `help` 104 `show this help` )
    ( args_opt p `memory` 109 `MB` `deploy: memory in MB (default 128)` )
    ( args_opt p `port` 112 `PUBLIC:GUEST` `deploy: publish a port (repeatable), e.g. 443:8080` )
    ( args_opt p `env` 101 `K=V` `deploy: environment variable (repeatable)` )
    ( args_flag p `wait` 119 `deploy: wait for the guest to stop; exit with its status` )
    ( args_opt p `timeout` 116 `S` `deploy: seconds to wait (default 30 to start, 300 with --wait)` )
    ? ( args_parse_argv p ) {} { ( __die ( args_error p ) ) ^ 2 }
    : ( Vec String ) ps ( args_positionals p )
    : i np ( vec_len [String] ps )
    ? | ( args_present p `help` ) == np 0 {
        : String u ( args_usage p )
        ( nurl_print ( string_data u ) )
        ( nurl_print `
commands:
  push   IMAGE.elf NAME[:TAG]    put the kernel in the registry
  deploy IMAGE.elf NAME [-- ARG…] push, then start it as instance NAME
  logs   NAME                    the instance's console
  ls                             instances and their state
  rm     NAME                    delete an instance
  rmi    NAME[:TAG]              delete an image

environment: UKC_TOKEN (or UNIKRAFT_API_TOKEN), UKC_METRO (default fra)
` )
        ^ 0
    } {}
    : String tok ( __token )
    ? == ( string_len tok ) 0 { ( __die `set UKC_TOKEN (or UNIKRAFT_API_TOKEN) to an API token` ) ^ 2 } {}
    : s cmd ( __pos ps 0 )
    ? ( nurl_str_eq cmd `push` ) {
        ? != np 3 { ( __die `push IMAGE.elf NAME[:TAG]` ) ^ 2 } {}
        ^ ( __cmd_push ( __pos ps 1 ) ( __pos ps 2 ) )
    } {}
    ? ( nurl_str_eq cmd `deploy` ) {
        ? < np 3 { ( __die `deploy IMAGE.elf NAME [-- ARG…]` ) ^ 2 } {}
        : ( Vec String ) gargs ( vec_new [String] )
        : ~ i k 3
        ~ < k np { ( vec_push [String] gargs ( string_clone ( vec_at [String] ps k ) ) ) = k + k 1 }
        ^ ( __cmd_deploy p ( __pos ps 1 ) ( __pos ps 2 ) gargs )
    } {}
    ? ( nurl_str_eq cmd `logs` ) {
        ? != np 2 { ( __die `logs NAME` ) ^ 2 } {}
        ^ ( __cmd_logs ( __pos ps 1 ) )
    } {}
    ? ( nurl_str_eq cmd `ls` ) { ^ ( __cmd_ls ) } {}
    ? ( nurl_str_eq cmd `rm` ) {
        ? != np 2 { ( __die `rm NAME` ) ^ 2 } {}
        ^ ( __cmd_rm ( __pos ps 1 ) )
    } {}
    ? ( nurl_str_eq cmd `rmi` ) {
        ? != np 2 { ( __die `rmi NAME[:TAG]` ) ^ 2 } {}
        ^ ( __cmd_rmi ( __pos ps 1 ) )
    } {}
    ( __die `unknown command (try --help)` )
    ^ 2
}
