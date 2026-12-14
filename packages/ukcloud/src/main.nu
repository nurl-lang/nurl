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
//   ukcloud volume create NAME --size MB | ls | rm NAME | import NAME DIR
//   (deploy takes --volume NAME:/PATH[:ro], repeatable)
//
// Credentials: UKC_TOKEN (or UNIKRAFT_API_TOKEN), the API token the
// console issues; UKC_METRO picks the metro (default `fra`). The token
// is sent to the platform's API and registry and nowhere else.
//
// What the guest needs from the platform — the boot-timer byte, the
// port notes its edge routes by, the command-line spelling — lives in
// the unikernel itself (unikernel/README.md, "Unikraft Cloud"); this is
// only the delivery.

$ `stdlib/core/io.nu`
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
$ `stdlib/std/process.nu`
$ `stdlib/std/random.nu`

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

// Never follow a redirect (it would re-send our credentials to wherever
// it points), and bound every socket operation.
@ __no_redirects → HttpOptions { ^ ( __opts_ms 60000 ) }

@ __opts_ms i ms → HttpOptions {
    : HttpOptions o ( http_options_default )
    = . o follow_redirects 0
    = . o timeout_ms ? > ms 0 ms 1
    = . o user_agent `nurl-ukcloud/0.1`
    ^ o
}

// One API call: the platform answers JSON with "status" "success" or
// an "errors"/"message" body, whatever the HTTP status.
@ __api s method s path s body → !Json String { ^ ( __api_ms method path body 60000 ) }

@ __api_ms s method s path s body i ms → !Json String {
    : String tok ( __token )
    : String hb ( __auth_blob `Bearer` tok `Content-Type: application/json\r\n` )
    : String url ( __api_url path )
    ?? ( http_request_with_opts method ( string_data url ) body ( string_data hb ) ( __opts_ms ms ) ) {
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

// Put one blob, unless the registry has it. Asking is a HEAD that does
// not follow: the registry may answer a blob it holds with a redirect to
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
    ?? ( http_request_with_opts `HEAD` ( string_data head_url ) `` ( string_data hb ) ( __no_redirects ) ) {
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
    // The session URL comes from the server, and the repository token is
    // about to go to it: only a path on the registry itself (relative,
    // or absolute on exactly its origin) gets it.
    : String put_url ( string_new )
    : String origin ( string_from ( __registry ) )
    ( string_push_str origin `/` )
    ? == ( string_get loc 0 ) 47 {
        ( string_push_str put_url ( __registry ) )
    } {
        ? ! ( string_starts_with loc ( string_data origin ) ) {
            ^ @ !String String { F ( string_from `the registry sent an upload Location outside itself; not sending the token there` ) }
        } {}
    }
    ( string_push_str put_url ( string_data loc ) )
    ?? ( string_index_of loc `?` ) { T _q → { ( string_push_str put_url `&digest=` ) } F → { ( string_push_str put_url `?digest=` ) } }
    ( string_push_str put_url ( string_data digest ) )
    : String phb ( __auth_blob `Bearer` rt `Content-Type: application/octet-stream\r\n` )
    ?? ( http_request_bytes_with_opts `PUT` ( string_data put_url ) data ( string_data phb ) ( __no_redirects ) ) {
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
    ?? ( http_request_bytes_with_opts `PUT` ( string_data url ) body ( string_data hb ) ( __no_redirects ) ) {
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

// Little-endian fields of an ELF file, 0 past its end.
@ __le ( Vec u ) b i off i n → i {
    ? > + off n ( vec_len [u] b ) { ^ 0 } {}
    : ~ i v 0
    : ~ i k - n 1
    ~ >= k 0 {
        = v | << v 8 # i ( vec_at [u] b + off k )
        = k - k 1
    }
    ^ v
}

// Does a PT_NOTE segment hold the Xen PVH entry note (owner "Xen",
// type 18, XEN_ELFNOTE_PHYS32_ENTRY)? That note is how the platform
// boots the image, so a file without one is refused before it is
// published.
@ __has_pvh_note ( Vec u ) b i off i size → b {
    : i end + off size
    ? > end ( vec_len [u] b ) { ^ F } {}
    : ~ i at off
    ~ <= + at 12 end {
        : i namesz ( __le b at 4 )
        : i descsz ( __le b + at 4 4 )
        : i typ ( __le b + at 8 4 )
        : i name_at + at 12
        ? & & == namesz 4 == typ 18 <= + name_at 4 end {
            ? & & == # i ( vec_at [u] b name_at ) 88 == # i ( vec_at [u] b + name_at 1 ) 101 & == # i ( vec_at [u] b + name_at 2 ) 110 == # i ( vec_at [u] b + name_at 3 ) 0 {
                ^ T
            } {}
        } {}
        // name and descriptor are each padded to 4 bytes
        = at + + name_at & + namesz 3 -4 & + descsz 3 -4
        ? | < namesz 0 < descsz 0 { ^ F } {}
    }
    ^ F
}

// Refused before anything goes over the network: what the platform
// boots is an x86-64 ELF executable (little-endian, ET_EXEC) whose
// program headers carry the PVH entry note.
@ __elf_ok s path → b {
    ?? ( read_file_bytes path ) {
        T b → {
            ? < ( vec_len [u] b ) 64 { ^ F } {}
            : b magic & & & == # i ( vec_at [u] b 0 ) 127 == # i ( vec_at [u] b 1 ) 69 == # i ( vec_at [u] b 2 ) 76 == # i ( vec_at [u] b 3 ) 70
            // ELFCLASS64, little-endian, ET_EXEC, EM_X86_64
            : b kind & & & == # i ( vec_at [u] b 4 ) 2 == # i ( vec_at [u] b 5 ) 1 == ( __le b 16 2 ) 2 == ( __le b 18 2 ) 62
            ? ! & magic kind { ^ F } {}
            : i phoff ( __le b 32 8 )
            : i phentsize ( __le b 54 2 )
            : i phnum ( __le b 56 2 )
            ? | | == phnum 0 != phentsize 56 > + phoff * phnum 56 ( vec_len [u] b ) { ^ F } {}
            : ~ i k 0
            ~ < k phnum {
                : i ph + phoff * k 56
                ? == ( __le b ph 4 ) 4 {
                    ? ( __has_pvh_note b ( __le b + ph 8 8 ) ( __le b + ph 32 8 ) ) { ^ T } {}
                } {}
                = k + k 1
            }
            ^ F
        }
        F _e → { ^ F }
    }
}

@ __cmd_push s elf s name → i {
    ? ! ( __elf_ok elf ) { ( __die `not an x86-64 PVH kernel image (an ELF executable with the Xen PVH note)` ) ^ 2 } {}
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
// name. T "" when the account has no such instance; F when the platform
// could not be asked — which is not the same answer.
@ __uuid_of s name i ms → !String String {
    ?? ( __api_ms `GET` `instances` `` ms ) {
        F e → { ^ @ !String String { F e } }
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
                                            ?? ( json_get inst `uuid` ) { T u → { ^ @ !String String { T ( string_from ( json_as_str u ) ) } } F → {} }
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
            ^ @ !String String { T ( string_new ) }
        }
    }
}

// `instances/<uuid><rest>`; F with the reason when NAME is no instance
// or the platform could not be asked.
@ __instance_path s name s rest i ms → !String String {
    ?? ( __uuid_of name ms ) {
        F e → { ^ @ !String String { F e } }
        T u → {
            ? == ( string_len u ) 0 { ^ @ !String String { F ( string_from `no such instance` ) } } {}
            : String path ( string_from `instances/` )
            ( string_push_str path ( string_data u ) )
            ( string_push_str path rest )
            ^ @ !String String { T path }
        }
    }
}

@ __instance_field s name s field i deadline → !String String {
    ? ( __late deadline ) { ^ @ !String String { F ( string_from `the deadline passed` ) } } {}
    ?? ( __instance_path name `` ( __left deadline ) ) {
        F e → { ^ @ !String String { F e } }
        T path → {
            ? ( __late deadline ) { ^ @ !String String { F ( string_from `the deadline passed` ) } } {}
            ?? ( __api_ms `GET` ( string_data path ) `` ( __left deadline ) ) {
                F e → { ^ @ !String String { F e } }
                T j → {
                    : String p ( string_from `data.instances.0.` )
                    ( string_push_str p field )
                    ?? ( json_get j ( string_data p ) ) { T v → { ^ @ !String String { T ( string_from ( json_as_str v ) ) } } F → {} }
                    ^ @ !String String { T ( string_new ) }
                }
            }
        }
    }
}

// Milliseconds left before an absolute `monotonic_ms` deadline (0 =
// none: a full minute per request). Every request of a bounded wait
// asks this anew, so none STARTS after the deadline. It does not bound a
// request already started: the transport's timeout applies to each socket
// read and write, not to the whole request, and the TCP dial has none yet
// (ext/http.nu). A request can therefore run past the deadline; whatever
// it answers then is discarded by the caller (`__late`).
@ __left i deadline → i {
    ? == deadline 0 { ^ 60000 } {}
    ^ - deadline ( monotonic_ms )
}

@ __late i deadline → b { ^ & != deadline 0 >= ( monotonic_ms ) deadline }

// A whole decimal number, nothing else (`128x`, `443:8080:9`, `` are not).
@ __digits String t → b {
    : i n ( string_len t )
    ? | == n 0 > n 9 { ^ F } {}
    : ~ i k 0
    ~ < k n {
        : i c ( string_get t k )
        ? | < c 48 > c 57 { ^ F } {}
        = k + k 1
    }
    ^ T
}

@ __cmd_deploy ArgParser p s elf s name ( Vec String ) gargs → i {
    : b wait ( args_present p `wait` )
    : String tmo ( args_value_or p `timeout` ? wait `300` `30` )
    ^ ( __deploy elf name ( args_value_or p `memory` `128` ) wait tmo ( args_values p `env` ) ( args_values p `port` ) ( args_values p `volume` ) gargs )
}

// Deploy ELF as instance NAME: push it, create the instance (memory,
// env, published ports, volumes, guest arguments), then wait for it to
// run — or, with `wait`, to stop, exiting with the guest's own status.
@ __deploy s elf s name String mem b wait String tmo ( Vec String ) envs ( Vec String ) ports ( Vec String ) vols ( Vec String ) gargs → i {
    ? ! ( __name_ok name ) { ( __die `an instance name is 1-63 of a-z 0-9 - _ .` ) ^ 2 } {}
    ? ! ( __elf_ok elf ) { ( __die `not an x86-64 PVH kernel image (an ELF executable with the Xen PVH note)` ) ^ 2 } {}
    : Json body ( json_obj_new )
    : b _a ( json_obj_set body `name` ( json_str_lit name ) )
    ? | ! ( __digits mem ) == ( nurl_str_to_int ( string_data mem ) ) 0 { ( __die `--memory takes a whole number of MB, e.g. 128` ) ^ 2 } {}
    : b _c ( json_obj_set body `memory_mb` ( json_int ( nurl_str_to_int ( string_data mem ) ) ) )
    : b _d ( json_obj_set body `autostart` ( json_bool T ) )
    : i tmo_s ( nurl_str_to_int ( string_data tmo ) )
    ? | | ! ( __digits tmo ) == tmo_s 0 > tmo_s 86400 { ( __die `--timeout takes whole seconds, 1-86400` ) ^ 2 } {}
    : Json env ( json_obj_new )
    : i ne ( vec_len [String] envs )
    : ~ i k 0
    ~ < k ne {
        : String kv ( vec_at [String] envs k )
        ?? ( string_index_of kv `=` ) {
            T eq → {
                ? == eq 0 { ( __die `--env takes K=V with a non-empty K` ) ^ 2 } {}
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
                    : String a ( string_substr pp 0 c )
                    : String d ( string_substr pp + c 1 - - ( string_len pp ) c 1 )
                    ? | ! ( __digits a ) ! ( __digits d ) { ( __die `--port takes PUBLIC:GUEST, e.g. 443:8080` ) ^ 2 } {}
                    = pport ( nurl_str_to_int ( string_data a ) )
                    = dst ( nurl_str_to_int ( string_data d ) )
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
    // --volume NAME:/PATH[:ro] attaches a volume, mounted in the guest
    // at PATH (the platform states it in `vfs.fstab`).
    : i nv ( vec_len [String] vols )
    ? > nv 0 {
        : Json va ( json_arr_new )
        = k 0
        ~ < k nv {
            : String vs ( vec_at [String] vols k )
            : ( Vec String ) parts ( string_split vs `:` )
            : i nparts ( vec_len [String] parts )
            ? | < nparts 2 > nparts 3 { ( __die `--volume takes NAME:/PATH or NAME:/PATH:ro` ) ^ 2 } {}
            : s vname ( string_data ( vec_at [String] parts 0 ) )
            : s vat ( string_data ( vec_at [String] parts 1 ) )
            ? ! ( __name_ok vname ) { ( __die `a volume name is 1-63 of a-z 0-9 - _ .` ) ^ 2 } {}
            ? | == ( nurl_str_len vat ) 0 != ( nurl_str_get vat 0 ) 47 { ( __die `--volume: the mount path must be absolute, e.g. www:/www` ) ^ 2 } {}
            : ~ b ro F
            ? == nparts 3 {
                ? == 0 ( nurl_str_eq ( string_data ( vec_at [String] parts 2 ) ) `ro` ) { ( __die `--volume: the third field may only be ro` ) ^ 2 } {}
                = ro T
            } {}
            : Json vo ( json_obj_new )
            : b _v1 ( json_obj_set vo `name` ( json_str_lit vname ) )
            : b _v2 ( json_obj_set vo `at` ( json_str_lit vat ) )
            : b _v3 ( json_obj_set vo `readonly` ( json_bool ro ) )
            : b _v4 ( json_arr_push va vo )
            = k + k 1
        }
        : b _v5 ( json_obj_set body `volumes` va )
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
    // Until it runs, or stops — within --timeout seconds of the
    // instance's creation, every request included: each one gets the
    // time that is left as its socket deadline, and an answer that
    // arrives after the deadline does not count. A guest that runs to
    // completion (--wait: a probe, a batch job) prints its console and
    // exits with ITS status; a server comes back `running`.
    : i deadline + ( monotonic_ms ) * 1000 tmo_s
    : ~ String last ( string_new )
    ~ ! ( __late deadline ) {
        ?? ( __instance_field name `state` deadline ) {
            F e → { = last e }
            T st → {
                ? ( __late deadline ) {} {
                    ? & ! wait != 0 ( nurl_str_eq ( string_data st ) `running` ) {
                        ( nurl_print `running\n` )
                        ^ 0
                    } {}
                    ? ( nurl_str_eq ( string_data st ) `stopped` ) {
                        ?? ( __log_bytes name deadline ) {
                            T t → {
                                // a console that came after the deadline is not an answer
                                ? ( __late deadline ) {} {
                                    ( write_bytes t )
                                    ^ ( __guest_exit t )
                                }
                            }
                            F e → {
                                ? ( __late deadline ) { = last e } { ( __die ( string_data e ) ) ^ 1 }
                            }
                        }
                    } {}
                }
            }
        }
        ? ( __late deadline ) {} { ( sleep_ms 250 ) }
    }
    ? > ( string_len last ) 0 { ( __die ( string_data last ) ) } {}
    ( __die ? wait `the instance did not stop in time` `the instance did not start in time` )
    ^ 124
}

// The console, all of it, as bytes (a guest may print anything, NUL
// included): the API hands it out in pages of at most 16383 bytes,
// base64. `ms` bounds every request.
@ __log_bytes s name i deadline → !( Vec u ) String {
    : ( Vec u ) out ( vec_new [u] )
    : ~ i off 0
    ~ T {
        ? ( __late deadline ) { ^ @ !( Vec u ) String { F ( string_from `the deadline passed` ) } } {}
        : ~ String path ( string_new )
        ?? ( __instance_path name `/log?offset=` ( __left deadline ) ) {
            F e → { ^ @ !( Vec u ) String { F e } }
            T pth → { = path pth }
        }
        ( string_push_int path off )
        ( string_push_str path `&limit=16383` )
        ? ( __late deadline ) { ^ @ !( Vec u ) String { F ( string_from `the deadline passed` ) } } {}
        ?? ( __api_ms `GET` ( string_data path ) `` ( __left deadline ) ) {
            F e → { ^ @ !( Vec u ) String { F e } }
            T j → {
                : ~ i end 0
                : ~ i avail 0
                ?? ( json_get j `data.instances.0.range.end` ) { T v → { = end ( json_as_int v ) } F → {} }
                ?? ( json_get j `data.instances.0.available.end` ) { T v → { = avail ( json_as_int v ) } F → {} }
                ?? ( json_get j `data.instances.0.output` ) {
                    T o → {
                        ?? ( b64_decode_vec ( json_as_str o ) ) {
                            T raw → {
                                : i rn ( vec_len [u] raw )
                                : ~ i k 0
                                ~ < k rn { ( vec_push [u] out ( vec_at [u] raw k ) ) = k + k 1 }
                            }
                            F _pe → {}
                        }
                    }
                    F → {}
                }
                ? | <= end off >= end avail { ^ @ !( Vec u ) String { T out } } {}
                = off end
            }
        }
    }
    ^ @ !( Vec u ) String { T out }
}

@ __cmd_logs s name → i {
    ?? ( __log_bytes name 0 ) {
        F e → { ( __die ( string_data e ) ) ^ 1 }
        T t → { ( write_bytes t ) ^ 0 }
    }
}

// The guest's exit status, from its console: a NURL unikernel ends with
// `[nurl-exit] N` (the platform reports no exit code of its own). The
// last such line counts; 124 when there is none — the same "never
// finished" the QEMU harness reports. Read over bytes, so a NUL earlier
// in the console hides nothing.
@ __guest_exit ( Vec u ) log → i {
    : ~ i code 124
    : i n ( vec_len [u] log )
    : ( Vec u ) pat ( __bytes_of ( string_from `[nurl-exit] ` ) )
    : i pn ( vec_len [u] pat )
    : ~ i k 0
    ~ <= + k pn n {
        : ~ b hit T
        : ~ i j 0
        ~ & hit < j pn { ? != ( vec_at [u] log + k j ) ( vec_at [u] pat j ) { = hit F } {} = j + j 1 }
        ? hit {
            : ~ i v 0
            : ~ i q + k pn
            : ~ b any F
            ~ & < q n & >= # i ( vec_at [u] log q ) 48 <= # i ( vec_at [u] log q ) 57 {
                = v + * v 10 - # i ( vec_at [u] log q ) 48
                = any T
                = q + q 1
            }
            ? any { = code v } {}
        } {}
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
    ?? ( __instance_path name `` 60000 ) {
        F e → { ( __die ( string_data e ) ) ^ 1 }
        T path → {
            ?? ( __api `DELETE` ( string_data path ) `` ) {
                F e → { ( __die ( string_data e ) ) ^ 1 }
                T _j → { ^ 0 }
            }
        }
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

// ── volumes ────────────────────────────────────────────────────────

// The UUID of the volume called NAME; T "" when there is none.
@ __volume_uuid s name → !String String {
    ?? ( __api `GET` `volumes` `` ) {
        F e → { ^ @ !String String { F e } }
        T j → {
            ?? ( json_get j `data.volumes` ) {
                T arr → {
                    : i n ( json_arr_len arr )
                    : ~ i k 0
                    ~ < k n {
                        ?? ( json_arr_get arr k ) {
                            T vo → {
                                ?? ( json_get vo `name` ) {
                                    T v → {
                                        ? != 0 ( nurl_str_eq ( json_as_str v ) name ) {
                                            ?? ( json_get vo `uuid` ) { T u → { ^ @ !String String { T ( string_from ( json_as_str u ) ) } } F → {} }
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
            ^ @ !String String { T ( string_new ) }
        }
    }
}

@ __cmd_volume_create s name String size → i {
    ? ! ( __name_ok name ) { ( __die `a volume name is 1-63 of a-z 0-9 - _ .` ) ^ 2 } {}
    ? | ! ( __digits size ) == ( nurl_str_to_int ( string_data size ) ) 0 { ( __die `--size takes a whole number of MB, e.g. 64` ) ^ 2 } {}
    : Json body ( json_obj_new )
    : b _a ( json_obj_set body `name` ( json_str_lit name ) )
    : b _b ( json_obj_set body `size_mb` ( json_int ( nurl_str_to_int ( string_data size ) ) ) )
    : String bs ( json_stringify body )
    ?? ( __api `POST` `volumes` ( string_data bs ) ) {
        F e → { ( __die ( string_data e ) ) ^ 1 }
        T j → {
            ?? ( json_get j `data.volumes.0.state` ) { T st → { ( nurl_print ( json_as_str st ) ) ( nurl_print `\n` ) } F → {} }
            ^ 0
        }
    }
}

@ __cmd_volume_ls → i {
    ?? ( __api `GET` `volumes` `` ) {
        F e → { ( __die ( string_data e ) ) ^ 1 }
        T j → {
            ?? ( json_get j `data.volumes` ) {
                T arr → {
                    : i n ( json_arr_len arr )
                    : ~ i k 0
                    ~ < k n {
                        ?? ( json_arr_get arr k ) {
                            T vo → {
                                ?? ( json_get vo `name` ) { T v → { ( nurl_print ( json_as_str v ) ) } F → {} }
                                ( nurl_print `\t` )
                                ?? ( json_get vo `size_mb` ) { T v → { ( nurl_print_int ( json_as_int v ) ) ( nurl_print ` MB` ) } F → {} }
                                ( nurl_print `\t` )
                                ?? ( json_get vo `state` ) { T v → { ( nurl_print ( json_as_str v ) ) } F → {} }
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

@ __cmd_volume_rm s name → i {
    ?? ( __volume_uuid name ) {
        F e → { ( __die ( string_data e ) ) ^ 1 }
        T u → {
            ? == ( string_len u ) 0 { ( __die `no such volume` ) ^ 1 } {}
            : String path ( string_from `volumes/` )
            ( string_push_str path ( string_data u ) )
            ?? ( __api `DELETE` ( string_data path ) `` ) {
                F e → { ( __die ( string_data e ) ) ^ 1 }
                T _j → { ^ 0 }
            }
        }
    }
}

// The toolchain checkout that builds the import guest: --toolchain,
// else $NURL_HOME, else the first directory upward from here that holds
// unikernel/build_unikernel.sh.
@ __toolchain String given → String {
    ? > ( string_len given ) 0 { ^ ( string_clone given ) } {}
    ?? ( env_get `NURL_HOME` ) {
        T h → {
            : String probe ( string_clone h )
            ( string_push_str probe `/unikernel/build_unikernel.sh` )
            ? ( file_exists ( string_data probe ) ) { ^ h } {}
        }
        F → {}
    }
    : ~ String dir ( string_from `.` )
    : ~ i up 0
    ~ < up 12 {
        : String probe2 ( string_clone dir )
        ( string_push_str probe2 `/unikernel/build_unikernel.sh` )
        ? ( file_exists ( string_data probe2 ) ) { ^ dir } {}
        ( string_push_str dir `/..` )
        = up + up 1
    }
    ^ ( string_new )
}

// Fill volume NAME with the tree at DIR: build the import guest with DIR
// baked into its image, run it once with the volume attached at
// /volume, and remove it again. The exit status is the guest's.
@ __cmd_volume_import s name s dir String tc_given → i {
    ? ! ( __name_ok name ) { ( __die `a volume name is 1-63 of a-z 0-9 - _ .` ) ^ 2 } {}
    ? ! ( file_exists dir ) { ( __die `import: no such directory` ) ^ 2 } {}
    // The guest mounts the volume at /.ukcloud-import/volume, beside the
    // tree it copies: a tree with an entry of that name at its top would
    // be mistaken for the mount, so it is refused up front.
    : String clash ( string_from dir )
    ( string_push_str clash `/.ukcloud-import` )
    ? ( file_exists ( string_data clash ) ) { ( __die `import: the directory has a top-level .ukcloud-import, the name the import guest mounts the volume under` ) ^ 2 } {}
    : String tc ( __toolchain tc_given )
    ? == ( string_len tc ) 0 { ( __die `import builds a guest with the NURL toolchain: run it inside a checkout, set NURL_HOME, or pass --toolchain DIR` ) ^ 2 } {}
    ?? ( __volume_uuid name ) {
        F e → { ( __die ( string_data e ) ) ^ 1 }
        T u → { ? == ( string_len u ) 0 { ( __die `no such volume (create it first: ukcloud volume create NAME --size MB)` ) ^ 1 } {} }
    }
    // The build happens in a private directory (mktemp -d: 0700): its
    // archive holds the whole tree, private files included. It goes
    // afterwards, whatever happened.
    : ~ String work ( string_new )
    ?? ( process_run1 `mktemp` `-d` ) {
        F _e → { ( __die `import: could not make a private build directory` ) ^ 1 }
        T o → { = work ( string_trim ( string_from ( output_stdout o ) ) ) }
    }
    ? == ( string_len work ) 0 { ( __die `import: could not make a private build directory` ) ^ 1 } {}
    : i rc ( __import_in work name dir tc )
    : i _rm ?? ( process_run2 `rm` `-rf` ( string_data work ) ) { T _o → 0 F _e → 1 }
    ^ rc
}

@ __import_in String work s name s dir String tc → i {
    : String elf ( string_clone work )
    ( string_push_str elf `/import.elf` )
    : String odir ( string_clone work )
    ( string_push_str odir `/build` )
    : String script ( string_clone tc )
    ( string_push_str script `/unikernel/build_unikernel.sh` )
    : String guest ( string_clone tc )
    ( string_push_str guest `/packages/ukcloud/guest/import.nu` )
    : ( Vec String ) bargs ( vec_new [String] )
    ( vec_push [String] bargs ( string_clone guest ) )
    ( vec_push [String] bargs ( string_from `--disk` ) )
    ( vec_push [String] bargs ( string_from `--fs` ) )
    ( vec_push [String] bargs ( string_from dir ) )
    ( vec_push [String] bargs ( string_from `-o` ) )
    ( vec_push [String] bargs ( string_clone elf ) )
    ( vec_push [String] bargs ( string_from `--out-dir` ) )
    ( vec_push [String] bargs ( string_clone odir ) )
    ( nurl_print `building the import guest…\n` )
    ?? ( process_run_strings ( string_data script ) bargs `` ) {
        F _pe → { ( __die `import: could not run build_unikernel.sh` ) ^ 1 }
        T out → {
            ? != ( output_exit_code out ) 0 {
                ( nurl_eprint ( output_stderr out ) )
                ( __die `import: building the import guest failed` )
                ^ 1
            } {}
        }
    }
    // The image is the kernel plus the tree; the guest needs room for
    // both and for one file at a time.
    : i esz ?? ( fs_stat ( string_data elf ) ) { T st → . st size F _ → 0 }
    : i mem_mb + 128 / * esz 3 1048576
    : String mem ( string_new )
    ( string_push_int mem ? > mem_mb 4096 4096 mem_mb )
    // A name of this invocation's own (8 random hex digits): never an
    // instance or image somebody else made, and short whatever the
    // volume's name is.
    : String iname ( string_from `imp-` )
    : String hex ( bytes_to_hex ( rand_bytes 4 ) )
    ( string_push_str iname ( string_data hex ) )
    : ( Vec String ) vols ( vec_new [String] )
    : String vspec ( string_from name )
    ( string_push_str vspec `:/.ukcloud-import/volume` )
    ( vec_push [String] vols vspec )
    : i rc ( __deploy ( string_data elf ) ( string_data iname ) mem T ( string_from `900` ) ( vec_new [String] ) ( vec_new [String] ) vols ( vec_new [String] ) )
    // Both go, and a leftover is reported: an instance left behind keeps
    // the volume attached.
    : i rr ( __cmd_rm ( string_data iname ) )
    : i ri ( __cmd_rmi ( string_data iname ) )
    ? && == rc 0 | != rr 0 != ri 0 {
        : String m ( string_from `import: the copy succeeded but the helper ` )
        ( string_push_str m ? != rr 0 `instance ` `image ` )
        ( string_push_str m ( string_data iname ) )
        ( string_push_str m ` could not be deleted` )
        ( __die ( string_data m ) )
        ^ 1
    } {}
    ^ rc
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
    ( args_opt p `volume` 118 `NAME:/PATH[:ro]` `deploy: attach a volume at PATH (repeatable)` )
    ( args_opt p `size` 115 `MB` `volume create: the volume's size in MB` )
    ( args_opt p `toolchain` 84 `DIR` `volume import: the NURL checkout that builds the import guest` )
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
  volume create NAME --size MB   a new (blank) volume; a guest formats it
  volume ls                      volumes, their sizes and states
  volume rm NAME                 delete a volume (no instance may hold it)
  volume import NAME DIR         copy DIR into the volume (ext4), with a
                                 one-off guest that has it attached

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
    ? ( nurl_str_eq cmd `ls` ) {
        ? != np 1 { ( __die `ls takes no operands` ) ^ 2 } {}
        ^ ( __cmd_ls )
    } {}
    ? ( nurl_str_eq cmd `rm` ) {
        ? != np 2 { ( __die `rm NAME` ) ^ 2 } {}
        ^ ( __cmd_rm ( __pos ps 1 ) )
    } {}
    ? ( nurl_str_eq cmd `rmi` ) {
        ? != np 2 { ( __die `rmi NAME[:TAG]` ) ^ 2 } {}
        ^ ( __cmd_rmi ( __pos ps 1 ) )
    } {}
    ? != 0 ( nurl_str_eq cmd `volume` ) {
        : s sub ( __pos ps 1 )
        ? != 0 ( nurl_str_eq sub `create` ) {
            ? != np 3 { ( __die `volume create NAME --size MB` ) ^ 2 } {}
            ? ! ( args_present p `size` ) { ( __die `volume create needs --size MB` ) ^ 2 } {}
            ^ ( __cmd_volume_create ( __pos ps 2 ) ( args_value_or p `size` `` ) )
        } {}
        ? != 0 ( nurl_str_eq sub `ls` ) {
            ? != np 2 { ( __die `volume ls takes no operands` ) ^ 2 } {}
            ^ ( __cmd_volume_ls )
        } {}
        ? != 0 ( nurl_str_eq sub `rm` ) {
            ? != np 3 { ( __die `volume rm NAME` ) ^ 2 } {}
            ^ ( __cmd_volume_rm ( __pos ps 2 ) )
        } {}
        ? != 0 ( nurl_str_eq sub `import` ) {
            ? != np 4 { ( __die `volume import NAME DIR` ) ^ 2 } {}
            ^ ( __cmd_volume_import ( __pos ps 2 ) ( __pos ps 3 ) ( args_value_or p `toolchain` `` ) )
        } {}
        ( __die `volume create | ls | rm | import (try --help)` )
        ^ 2
    } {}
    ( __die `unknown command (try --help)` )
    ^ 2
}
