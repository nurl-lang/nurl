// stdlib/ext/acme.nu — an ACME client (RFC 8555): certificates from a CA
// such as Let's Encrypt, issued and renewed with no one at the keyboard.
//
// The client speaks the protocol and nothing else: a server that uses it
// publishes the http-01 answers itself (`publish` / `unpublish`, called
// with a token and its key authorization; the CA fetches
// http://<name>/.well-known/acme-challenge/<token>), and keeps the files.
//
//   ( acme_new dir_url account_key opt )        → !Acme String      the directory read
//   ( acme_account a contact )                  → !v String         an account, made or found (kid)
//   ( acme_issue a names cert_key publish unpublish replaces ) → !String String
//                                                 order → http-01 → finalize → the PEM chain
//   ( acme_renewal_at a cert_pem now )          → i                 when to renew (unix s)
//   ( acme_cert_id cert_pem )                   → String            RFC 9773 §4.1 certID
//   ( acme_thumbprint a )                       → String            RFC 7638, of the account key
//
// Keys are P-256 scalars: std/x509_gen.nu ec_p256_key_new makes one,
// ec_p256_key_pem writes it and std/pkey.nu ec_p256_priv_from_pem reads it.
//
// Requests are JWS (RFC 7515, flattened JSON) signed ES256 with the
// account key: `jwk` before the account exists, its URL (`kid`) after.
// Each takes the nonce the last answer gave (Replay-Nonce); a badNonce
// refusal is retried, up to three times, with the fresh one it carries
// (§6.5). Errors
// carry the CA's problem document (RFC 7807): its type and detail.
//
// Renewal (RFC 9773, ACME Renewal Information): when the directory has
// renewalInfo, the CA's suggested window decides — a time in it, the
// same for the same certificate; otherwise two thirds into the
// certificate's life. A renewal order names the certificate it replaces.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/encode.nu`
$ `stdlib/std/hash_sha256.nu`
$ `stdlib/std/ecdsa_p256.nu`
$ `stdlib/std/x509.nu`
$ `stdlib/std/x509_gen.nu`
$ `stdlib/std/csr.nu`
$ `stdlib/std/pkey.nu`
$ `stdlib/std/time.nu`
$ `stdlib/ext/json.nu`
$ `stdlib/ext/http.nu`

// A session with one CA under one account.
: Acme {
    String new_nonce
    String new_account
    String new_order
    String renewal_info  // "" when the CA has no ARI
    ( Vec u ) key  // the account's P-256 scalar
    ( Vec u ) point  // its point, 0x04 || X || Y
    String kid  // the account's URL; "" until acme_account
    String nonce  // the next request's
    HttpOptions opt
}

// ── helpers ─────────────────────────────────────────────────────────

@ __ac_err s what s detail → String {
    : String m ( string_from what )
    ? > ( nurl_str_len detail ) 0 {
        ( string_push_str m `: ` )
        ( string_push_str m detail )
    } {}
    ^ m
}

// A response field, its name compared without case; "" when absent.
@ __ac_header Response r s name → String {
    : i n ( http_header_count r )
    : ~ i k 0
    ~ < k n {
        ? ( __ac_ieq ( http_header_name r k ) name ) { ^ ( string_from ( http_header_value r k ) ) } {}
        = k + k 1
    }
    ^ ( string_new )
}

@ __ac_ieq s a s b → b {
    : ( Slice u ) x ( slice_of_str a )
    : ( Slice u ) y ( slice_of_str b )
    : i n ( slice_len [u] x )
    ? != n ( slice_len [u] y ) { ^ F } {}
    : ~ i k 0
    ~ < k n {
        : i p ( slice_byte x k )
        : i q ( slice_byte y k )
        ? != ? & >= p 65 <= p 90 + p 32 p ? & >= q 65 <= q 90 + q 32 q { ^ F } {}
        = k + k 1
    }
    ^ T
}

// A string field of a JSON object, copied; "" when absent.
@ __ac_str Json j s key → String {
    ^ ?? ( json_obj_get j key ) { T v → ( string_from ( json_str_data v ) ) F → ( string_new ) }
}

@ __ac_json Response r → !Json String {
    ?? ( json_parse_bytes ( http_body_bytes r ) ) {
        T j → { ^ @ !Json String { T j } }
        F e → { ^ @ !Json String { F ( __ac_err `acme: the CA's answer is not JSON` ( string_data ( json_format_error e ) ) ) } }
    }
}

// The CA's problem document (RFC 7807) as a message: "type: detail".
@ __ac_problem Response r s what → String {
    : String m ( string_from what )
    ( string_push_str m ` (HTTP ` )
    ( string_push_int m ( http_status r ) )
    ( string_push_str m `)` )
    ?? ( json_parse_bytes ( http_body_bytes r ) ) {
        T j → {
            : String ty ( __ac_str j `type` )
            : String de ( __ac_str j `detail` )
            ? > ( string_len ty ) 0 { ( string_push_str m `: ` ) ( string_append m ty ) } {}
            ? > ( string_len de ) 0 { ( string_push_str m ` — ` ) ( string_append m de ) } {}
        }
        F _ → {}
    }
    ^ m
}

@ __ac_b64 ( Vec u ) v → String { ^ ( b64_url_encode_vec v ) }

@ __ac_bytes String s → ( Vec u ) { ^ ( slice_to_vec [u] ( string_bytes s ) ) }

@ __ac_b64s String s → String { ^ ( b64_url_encode_vec ( __ac_bytes s ) ) }

// The account key as a JWK (RFC 7517), its members in the order RFC 7638
// hashes them: crv, kty, x, y.
@ __ac_jwk ( Vec u ) pt → String {
    : String m ( string_from `{"crv":"P-256","kty":"EC","x":"` )
    ( string_append m ( __ac_b64 ( bytes_slice pt 1 33 ) ) )
    ( string_push_str m `","y":"` )
    ( string_append m ( __ac_b64 ( bytes_slice pt 33 65 ) ) )
    ( string_push_str m `"}` )
    ^ m
}

// ── keys ────────────────────────────────────────────────────────────

// The JWK thumbprint (RFC 7638) of the account key: the key
// authorization's second half.
@ acme_thumbprint Acme a → String {
    ^ ( __ac_b64 ( sha256_pure ( __ac_bytes ( __ac_jwk . a point ) ) ) )
}

// ── the directory, nonces, signed requests ──────────────────────────

// A session with the CA whose directory is at `dir_url`, under the
// account key `account_key` (a P-256 scalar: ec_p256_key_new, or one read
// back from where it was kept). Redirects are not followed: an ACME
// answer's Location names a resource.
@ acme_new s dir_url ( Vec u ) account_key HttpOptions opt0 → !Acme String {
    : HttpOptions opt @ HttpOptions { . opt0 timeout_ms . opt0 connect_timeout_ms 0 0 . opt0 verify_tls . opt0 user_agent }
    : Response r ?? ( http_request_with_opts `GET` dir_url `` `` opt ) {
        T x → x
        F e → { ^ @ !Acme String { F ( __ac_err `acme: cannot read the directory` ( http_err_name e ) ) } }
    }
    ? != ( http_status r ) 200 { ^ @ !Acme String { F ( __ac_problem r `acme: cannot read the directory` ) } } {}
    : Json d ?? ( __ac_json r ) { T x → x F m → { ^ @ !Acme String { F m } } }
    : String nn ( __ac_str d `newNonce` )
    : String na ( __ac_str d `newAccount` )
    : String no ( __ac_str d `newOrder` )
    ? | | == ( string_len nn ) 0 == ( string_len na ) 0 == ( string_len no ) 0 {
        ^ @ !Acme String { F ( string_from `acme: the directory lacks newNonce, newAccount or newOrder` ) }
    } {}
    ? != ( vec_len [u] account_key ) 32 { ^ @ !Acme String { F ( string_from `acme: the account key is not a P-256 scalar` ) } } {}
    : ( Vec u ) pt ( p256_ecdh_keygen account_key )
    ^ @ !Acme String { T @ Acme { nn na no ( __ac_str d `renewalInfo` ) ( bytes_slice account_key 0 32 ) pt ( string_new ) ( string_new ) opt } }
}

@ __ac_fresh_nonce inout Acme a → !v String {
    : Response r ?? ( http_request_with_opts `HEAD` ( string_data . a new_nonce ) `` `` . a opt ) {
        T x → x
        F e → { ^ @ !v String { F ( __ac_err `acme: no nonce` ( http_err_name e ) ) } }
    }
    : String n ( __ac_header r `Replay-Nonce` )
    ? == ( string_len n ) 0 { ^ @ !v String { F ( __ac_problem r `acme: no nonce` ) } } {}
    = . a nonce n
    ^ @ !v String { T }
}

// The flattened JWS (RFC 7515 §7.2.2) of `payload` for `url`; "" payload:
// POST-as-GET (§6.3).
@ _ac_jws Acme a s url s payload → String {
    : String ph ( string_from `{"alg":"ES256",` )
    ? > ( string_len . a kid ) 0 {
        ( string_push_str ph `"kid":"` )
        ( string_append ph . a kid )
        ( string_push_str ph `",` )
    } {
        ( string_push_str ph `"jwk":` )
        ( string_append ph ( __ac_jwk . a point ) )
        ( string_push_str ph `,` )
    }
    ( string_push_str ph `"nonce":"` )
    ( string_append ph . a nonce )
    ( string_push_str ph `","url":"` )
    ( string_push_str ph url )
    ( string_push_str ph `"}` )
    : String p64 ( __ac_b64s ph )
    : String b64 ( __ac_b64s ( string_from payload ) )
    : String input ( string_clone p64 )
    ( string_push_str input `.` )
    ( string_append input b64 )
    // ES256: the raw r || s, 64 bytes (RFC 7518 §3.4), not DER
    : ( Vec u ) sig ( ecdsa_p256_sign . a key ( sha256_pure ( __ac_bytes input ) ) )
    : String m ( string_from `{"protected":"` )
    ( string_append m p64 )
    ( string_push_str m `","payload":"` )
    ( string_append m b64 )
    ( string_push_str m `","signature":"` )
    ( string_append m ( __ac_b64 sig ) )
    ( string_push_str m `"}` )
    ^ m
}

// POST a signed `payload` to `url`. The answer's nonce is kept for the
// next request; a badNonce refusal is tried again with it, up to three
// times.
@ __ac_post inout Acme a s url s payload s accept → !Response String {
    : ~ i tries 0
    ~ T {
        ? == ( string_len . a nonce ) 0 {
            ?? ( __ac_fresh_nonce a ) { T _ → {} F m → { ^ @ !Response String { F m } } }
        } {}
        : String body ( _ac_jws a url payload )
        : String hdr ( string_from `Content-Type: application/jose+json\r\n` )
        ? > ( nurl_str_len accept ) 0 {
            ( string_push_str hdr `Accept: ` )
            ( string_push_str hdr accept )
            ( string_push_str hdr `\r\n` )
        } {}
        : Response r ?? ( http_request_with_opts `POST` url ( string_data body ) ( string_data hdr ) . a opt ) {
            T x → x
            F e → { ^ @ !Response String { F ( __ac_err `acme: request failed` ( http_err_name e ) ) } }
        }
        = . a nonce ( __ac_header r `Replay-Nonce` )
        ? & == ( http_status r ) 400 < tries 3 {
            : b bad ?? ( json_parse_bytes ( http_body_bytes r ) ) {
                T j → ( string_eq ( __ac_str j `type` ) ( string_from `urn:ietf:params:acme:error:badNonce` ) )
                F _ → F
            }
            ? bad { = tries + tries 1 continue } {}
        } {}
        ^ @ !Response String { T r }
    }
    ^ @ !Response String { F ( string_from `acme: unreachable` ) }
}

// ── account ─────────────────────────────────────────────────────────

// Make the account for this key, or find the one it has (RFC 8555 §7.3):
// its URL becomes the `kid` of every later request. `contact`: an e-mail
// address, or "" for none. The CA's terms of service are agreed to.
@ acme_account inout Acme a s contact → !v String {
    : String p ( string_from `{"termsOfServiceAgreed":true` )
    ? > ( nurl_str_len contact ) 0 {
        ( string_push_str p `,"contact":["mailto:` )
        ( string_push_str p contact )
        ( string_push_str p `"]` )
    } {}
    ( string_push_str p `}` )
    = . a kid ( string_new )
    : String url ( string_clone . a new_account )
    : Response r ?? ( __ac_post a ( string_data url ) ( string_data p ) `` ) { T x → x F m → { ^ @ !v String { F m } } }
    : i st ( http_status r )
    ? & != st 200 != st 201 { ^ @ !v String { F ( __ac_problem r `acme: no account` ) } } {}
    : String loc ( __ac_header r `Location` )
    ? == ( string_len loc ) 0 { ^ @ !v String { F ( string_from `acme: the account has no URL (Location)` ) } } {}
    = . a kid loc
    ^ @ !v String { T }
}

// ── orders ──────────────────────────────────────────────────────────

// POST-as-GET a resource and read it as JSON.
@ __ac_get inout Acme a s url s what → !Json String {
    : Response r ?? ( __ac_post a url `` `` ) { T x → x F m → { ^ @ !Json String { F m } } }
    ? != ( http_status r ) 200 { ^ @ !Json String { F ( __ac_problem r what ) } } {}
    ^ ( __ac_json r )
}

// Ask again until `url`'s status is no longer one of the two waiting
// ones, within `limit_ms`; the resource's last state.
@ __ac_poll inout Acme a s url s wait1 s wait2 i limit_ms s what → !Json String {
    : i until + ( now_ms ) limit_ms
    : ~ i pause 200
    ~ T {
        : Json j ?? ( __ac_get a url what ) { T x → x F m → { ^ @ !Json String { F m } } }
        : String st ( __ac_str j `status` )
        : b waiting | ( string_eq st ( string_from wait1 ) ) ( string_eq st ( string_from wait2 ) )
        ? ! waiting { ^ @ !Json String { T j } } {}
        ? > ( now_ms ) until {
            : String m ( string_from what )
            ( string_push_str m `: still ` )
            ( string_append m st )
            ^ @ !Json String { F m }
        } {}
        ( sleep_ms pause )
        = pause ? < pause 2000 * pause 2 2000
    }
    ^ @ !Json String { F ( string_from `acme: unreachable` ) }
}

// Why an authorization failed: its http-01 challenge's error.
@ __ac_authz_why Json z → String {
    : String m ( string_from `acme: the CA refused the challenge` )
    ?? ( json_obj_get z `challenges` ) {
        T cs → {
            : i n ( json_arr_len cs )
            : ~ i k 0
            ~ < k n {
                ?? ( json_arr_get cs k ) {
                    T c → {
                        ?? ( json_obj_get c `error` ) {
                            T e → {
                                ( string_push_str m `: ` )
                                ( string_append m ( __ac_str e `type` ) )
                                ( string_push_str m ` — ` )
                                ( string_append m ( __ac_str e `detail` ) )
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
    ^ m
}

// Prove control of one name (§7.5, §8.3): its http-01 challenge,
// published, answered, and waited for.
@ __ac_authorize inout Acme a s authz_url ( @ v s s ) publish ( @ v s ) unpublish → !v String {
    : Json z ?? ( __ac_get a authz_url `acme: cannot read an authorization` ) { T x → x F m → { ^ @ !v String { F m } } }
    : String zst ( __ac_str z `status` )
    ? ( string_eq zst ( string_from `valid` ) ) { ^ @ !v String { T } } {}
    : ~ String token ( string_new )
    : ~ String curl ( string_new )
    ?? ( json_obj_get z `challenges` ) {
        T cs → {
            : i n ( json_arr_len cs )
            : ~ i k 0
            ~ < k n {
                ?? ( json_arr_get cs k ) {
                    T c → {
                        ? & == ( string_len token ) 0 ( string_eq ( __ac_str c `type` ) ( string_from `http-01` ) ) {
                            = token ( __ac_str c `token` )
                            = curl ( __ac_str c `url` )
                        } {}
                    }
                    F → {}
                }
                = k + k 1
            }
        }
        F → {}
    }
    ? | == ( string_len token ) 0 == ( string_len curl ) 0 {
        ^ @ !v String { F ( string_from `acme: the CA offers no http-01 challenge` ) }
    } {}
    // a token is base64url (§8.1): nothing else goes into a path
    ? ! ( __ac_token_ok token ) { ^ @ !v String { F ( string_from `acme: a challenge token that is not base64url` ) } } {}
    : String ka ( string_clone token )
    ( string_push_str ka `.` )
    ( string_append ka ( acme_thumbprint a ) )
    ( publish ( string_data token ) ( string_data ka ) )
    // (what went wrong, "" for nothing; the answer is withdrawn either way)
    : ~ String why ( string_new )
    ?? ( __ac_post a ( string_data curl ) `{}` `` ) {
        T r → {
            ? != ( http_status r ) 200 { = why ( __ac_problem r `acme: the challenge was not taken` ) } {
                ?? ( __ac_poll a authz_url `pending` `processing` 60000 `acme: the authorization` ) {
                    T z2 → {
                        ? ! ( string_eq ( __ac_str z2 `status` ) ( string_from `valid` ) ) { = why ( __ac_authz_why z2 ) } {}
                    }
                    F m → { = why m }
                }
            }
        }
        F m → { = why m }
    }
    ( unpublish ( string_data token ) )
    ? > ( string_len why ) 0 { ^ @ !v String { F why } } {}
    ^ @ !v String { T }
}

@ __ac_token_ok String t → b {
    : ( Slice u ) b ( string_bytes t )
    : i n ( slice_len [u] b )
    ? < n 1 { ^ F } {}
    : ~ i k 0
    ~ < k n {
        : i c ( slice_byte b k )
        ? ! | | | | & >= c 65 <= c 90 & >= c 97 <= c 122 & >= c 48 <= c 57 == c 45 == c 95 { ^ F } {}
        = k + k 1
    }
    ^ T
}

// A newOrder payload (§7.4): an identifier for each of `names`, and the
// certificate it replaces unless `replaces` is "" (RFC 9773 §5).
@ __ac_order_payload ( Vec String ) names s replaces → String {
    : i nn ( vec_len [String] names )
    : ( Vec u ) op ( vec_new [u] )
    : JsonWriter w ( json_writer )
    ( jw_obj w op )
    ( jw_key w op `identifiers` )
    ( jw_arr w op )
    : ~ i k 0
    ~ < k nn {
        ( jw_obj w op )
        ( jw_key w op `type` ) ( jw_str w op `dns` )
        ( jw_key w op `value` ) ( jw_string w op ( vec_at [String] names k ) )
        ( jw_end w op )
        = k + k 1
    }
    ( jw_end w op )
    ? > ( nurl_str_len replaces ) 0 {
        ( jw_key w op `replaces` ) ( jw_str w op replaces )
    } {}
    ( jw_end w op )
    ^ ( string_from_vec op )
}

// The CA's answer to a newOrder for `names` naming `replaces` (when the
// CA has ARI): if it refuses the replacement — alreadyReplaced (RFC 9773
// §5), or malformed, as a CA answers a certID it does not know — its
// answer to the same order without it. Any other refusal (rateLimited,
// say) is the answer.
@ __ac_new_order inout Acme a ( Vec String ) names s replaces → !Response String {
    : b named & > ( nurl_str_len replaces ) 0 > ( string_len . a renewal_info ) 0
    : String nou ( string_clone . a new_order )
    ?? ( __ac_post a ( string_data nou ) ( string_data ( __ac_order_payload names ? named replaces `` ) ) `` ) {
        T r → { ? ! & named ( __ac_refused_replaces r ) { ^ @ !Response String { T r } } {} }
        F m → { ^ @ !Response String { F m } }
    }
    ^ ( __ac_post a ( string_data nou ) ( string_data ( __ac_order_payload names `` ) ) `` )
}

// The CA refused an order for its `replaces`: a 4xx whose problem
// document says alreadyReplaced or malformed.
@ __ac_refused_replaces Response r → b {
    : i st ( http_status r )
    ? | < st 400 >= st 500 { ^ F } {}
    : Json j ?? ( __ac_json r ) { T v → v F _ → { ^ F } }
    : String t ( __ac_str j `type` )
    ^ | ( string_eq t ( string_from `urn:ietf:params:acme:error:alreadyReplaced` ) ) ( string_eq t ( string_from `urn:ietf:params:acme:error:malformed` ) )
}

// A certificate for `names` (the first its subject), its key `cert_key`
// (a P-256 scalar): an order (§7.4), each name proved over http-01, the
// order finalized with a CSR (std/csr.nu), and the chain downloaded — its
// PEM, leaf first. `replaces`: the certID (acme_cert_id) of the
// certificate this one renews, or "" (RFC 9773 §5). An order naming it
// that the CA refuses (a certificate it does not know — another CA's — or
// one replaced already: a 4xx) is placed again without it, once.
@ acme_issue inout Acme a ( Vec String ) names ( Vec u ) cert_key ( @ v s s ) publish ( @ v s ) unpublish s replaces → !String String {
    : i nn ( vec_len [String] names )
    ? == nn 0 { ^ @ !String String { F ( string_from `acme: an order needs a name` ) } } {}
    ? == ( string_len . a kid ) 0 { ^ @ !String String { F ( string_from `acme: no account (acme_account first)` ) } } {}
    : Response r ?? ( __ac_new_order a names replaces ) { T x → x F m → { ^ @ !String String { F m } } }
    ? != ( http_status r ) 201 { ^ @ !String String { F ( __ac_problem r `acme: the order was refused` ) } } {}
    : String order_url ( __ac_header r `Location` )
    : Json o ?? ( __ac_json r ) { T x → x F m → { ^ @ !String String { F m } } }
    : String fin ( __ac_str o `finalize` )
    : ( Vec String ) authz ( vec_new [String] )
    ?? ( json_obj_get o `authorizations` ) {
        T zs → {
            : i nz ( json_arr_len zs )
            : ~ i j 0
            ~ < j nz {
                ?? ( json_arr_get zs j ) { T z → { ( vec_push [String] authz ( string_from ( json_str_data z ) ) ) } F → {} }
                = j + j 1
            }
        }
        F → {}
    }
    ? | == ( string_len order_url ) 0 == ( string_len fin ) 0 { ^ @ !String String { F ( string_from `acme: the order lacks its URL or finalize` ) } } {}
    : i na ( vec_len [String] authz )
    : ~ i j 0
    ~ < j na {
        ?? ( __ac_authorize a ( string_data ( vec_at [String] authz j ) ) publish unpublish ) {
            T _ → {}
            F m → { ^ @ !String String { F m } }
        }
        = j + j 1
    }
    // finalize (§7.4): the CSR names every name, its key the certificate's
    : ( Vec u ) csr ( csr_generate_p256 ( string_data ( vec_at [String] names 0 ) ) names cert_key )
    : String fp ( string_from `{"csr":"` )
    ( string_append fp ( __ac_b64 csr ) )
    ( string_push_str fp `"}` )
    : Response fr ?? ( __ac_post a ( string_data fin ) ( string_data fp ) `` ) { T x → x F m → { ^ @ !String String { F m } } }
    ? != ( http_status fr ) 200 { ^ @ !String String { F ( __ac_problem fr `acme: finalize was refused` ) } } {}
    : Json done ?? ( __ac_poll a ( string_data order_url ) `ready` `processing` 120000 `acme: the order` ) { T x → x F m → { ^ @ !String String { F m } } }
    ? ! ( string_eq ( __ac_str done `status` ) ( string_from `valid` ) ) {
        : String m ( string_from `acme: the order ended ` )
        ( string_append m ( __ac_str done `status` ) )
        ^ @ !String String { F m }
    } {}
    : String cu ( __ac_str done `certificate` )
    : Response cr ?? ( __ac_post a ( string_data cu ) `` `application/pem-certificate-chain` ) { T x → x F m → { ^ @ !String String { F m } } }
    ? != ( http_status cr ) 200 { ^ @ !String String { F ( __ac_problem cr `acme: cannot download the certificate` ) } } {}
    : String pem ( string_from_vec ( http_body_bytes cr ) )
    ? ! ( string_starts_with pem `-----BEGIN CERTIFICATE-----` ) { ^ @ !String String { F ( string_from `acme: the download is not a PEM chain` ) } } {}
    ^ @ !String String { T pem }
}

// ── renewal ─────────────────────────────────────────────────────────

// The DER of the first certificate in a PEM chain; empty when none.
@ __ac_leaf_der s pem → ( Vec u ) {
    ^ ?? ( pem_to_der pem ) { T d → d F _ → ( vec_new [u] ) }
}

// RFC 9773 §4.1: base64url(the leaf's Authority Key Identifier keyIdentifier)
// "." base64url(the DER content of its serialNumber); "" when the leaf has
// no AKI (a CA's certificates have one).
@ acme_cert_id s cert_pem → String {
    : ( Vec u ) der ( __ac_leaf_der cert_pem )
    ? == ( vec_len [u] der ) 0 { ^ ( string_new ) } {}
    : DerTlv cert ( der_at der 0 )
    : DerTlv tbs ( _der_child der cert )
    : ~ DerTlv f ( _der_child der tbs )
    // [0] version, then the serial
    ? == . f tag 160 { = f ( _der_next der f ) } {}
    ? != . f tag 2 { ^ ( string_new ) } {}
    : ( Vec u ) serial ( _der_content der f )
    // past signature, issuer, validity, subject, spki to [3] extensions
    : ~ DerTlv g ( _der_next der f )
    : ~ i hop 0
    ~ & < hop 6 & != . g ok 0 != . g tag 163 { = g ( _der_next der g ) = hop + hop 1 }
    ? | == . g ok 0 != . g tag 163 { ^ ( string_new ) } {}
    : i end + . g start . g len
    : DerTlv exts ( _der_child der g )
    : i xend + . exts start . exts len
    : ~ DerTlv e ( _der_child der exts )
    ~ & != . e ok 0 < . e start xend {
        : DerTlv oid ( _der_child der e )
        ? ( _der_oid_is der oid `551d23` ) {
            // extnValue OCTET STRING { SEQ { [0] keyIdentifier … } }, past
            // an optional critical BOOLEAN
            : ~ DerTlv v ( _der_next der oid )
            ? == . v tag 1 { = v ( _der_next der v ) } {}
            : DerTlv aki ( _der_child der v )
            : DerTlv kid ( _der_child der aki )
            ? & != . kid ok 0 == . kid tag 128 {
                : String id ( __ac_b64 ( _der_content der kid ) )
                ( string_push_str id `.` )
                ( string_append id ( __ac_b64 serial ) )
                ^ id
            } {}
            ^ ( string_new )
        } {}
        = e ( _der_next der e )
    }
    ^ ( string_new )
}

// std/x509.nu's YYYYMMDDHHMMSS (UTC) as unix seconds.
@ __ac_unix i st → i {
    : i y / st 10000000000
    : i mo % / st 100000000 100
    : i d % / st 1000000 100
    ^ ( time_to_unix @ Time { y mo d % / st 10000 100 % / st 100 100 % st 100 0 0 } )
}

// When to look at `cert_pem` again (unix seconds), renewing it when that
// time has come: within the CA's suggested window (RFC 9773 §4.2) when it
// has ARI — a point in it chosen by the certificate, so a restart does not
// move it — else two thirds into the certificate's life. Sooner when the
// CA asks for the window to be fetched again first (Retry-After, §4.3.2;
// six hours without one): the window is fetched anew then and may have
// moved. The point is chosen in the part of the window before a fifth of
// the life is left, when the window starts before then: an order can take
// minutes, and a point at the end of a window that runs to the expiry (a
// test CA's) would leave the certificate expired while it is renewed. A
// window that starts later is the CA's to decide, and is kept. When the
// window cannot be fetched, the two-thirds point still holds, but the
// window is asked for again first (§4.3.3): when the CA says (Retry-After,
// six hours without one), or in an hour when it did not answer. An expired
// certificate is due now, before any request (ARI is for certificates
// still valid, §4.3); 0: the certificate cannot be read (renew now).
@ acme_renewal_at inout Acme a s cert_pem i now → i {
    : X509 leaf ( x509_parse ( __ac_leaf_der cert_pem ) )
    ? ! . leaf ok { ^ 0 } {}
    : i nb ( __ac_unix . leaf not_before )
    : i na ( __ac_unix . leaf not_after )
    ? >= now na { ^ now } {}
    : i life - na nb
    : i fallback + nb / * life 2 3
    ? == ( string_len . a renewal_info ) 0 { ^ fallback } {}
    : String id ( acme_cert_id cert_pem )
    ? == ( string_len id ) 0 { ^ fallback } {}
    : String url ( string_clone . a renewal_info )
    ? ! ( string_ends_with url `/` ) { ( string_push_str url `/` ) } {}
    ( string_append url id )
    : Response r ?? ( http_request_with_opts `GET` ( string_data url ) `` `` . a opt ) {
        T x → x
        F _ → { ^ ? < fallback + now 3600 fallback + now 3600 }
    }
    : i again + now ( __ac_retry_after r now )
    : i soon ? < fallback again fallback again
    ? != ( http_status r ) 200 { ^ soon } {}
    : Json j ?? ( __ac_json r ) { T x → x F _ → { ^ soon } }
    : i ws ?? ( json_get j `suggestedWindow.start` ) { T v → ?? ( time_parse_iso ( json_str_data v ) ) { T t → t F _ → 0 } F → 0 }
    : i we ?? ( json_get j `suggestedWindow.end` ) { T v → ?? ( time_parse_iso ( json_str_data v ) ) { T t → t F _ → 0 } F → 0 }
    ? | == ws 0 < we ws { ^ soon } {}
    // a fixed point of the window per certificate: its serial's bytes
    : ( Vec u ) h ( sha256_pure ( __ac_bytes id ) )
    : i frac & | << # i ( vec_at [u] h 0 ) 8 # i ( vec_at [u] h 1 ) 65535
    : i latest - na / life 5
    : i end ? & > latest ws < latest we latest we
    : i at + ws / * - end ws frac 65536
    ^ ? < again at again at
}

// The seconds an ARI answer asks the client to wait before fetching the
// window again (Retry-After: delta-seconds, or an HTTP-date less `now`),
// held to a minute .. a day; six hours when it gives none it can read
// (RFC 9773 §4.3.2, RFC 9110 §10.2.3).
@ __ac_retry_after Response r i now → i {
    : String h ( __ac_header r `Retry-After` )
    : i n ?? ( string_to_int h ) {
        T v → v
        F _ → ?? ( http_date_parse ( string_data h ) ) { T t → - t now F _ → 21600 }
    }
    ? < n 60 { ^ 60 } {}
    ? > n 86400 { ^ 86400 } {}
    ^ n
}
