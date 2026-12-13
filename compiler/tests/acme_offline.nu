// acme_offline.nu — stdlib/ext/acme.nu without a CA: what can be checked
// against fixed vectors.
//
//   thumbprint      RFC 7638 of the JWK for the key 1 (the point G),
//                   computed independently (Python hashlib)
//   jws_header      a request's protected header: ES256, the jwk before
//                   an account and its kid after, the nonce, the url
//   jws_signature   the signature is the raw r || s over
//                   protected.payload, and verifies under the account key
//   post_as_get     an empty payload is the empty string (RFC 8555 §6.3)
//   cert_id         RFC 9773 §4.1 for a leaf whose AKI and serial openssl
//                   reports (the serial's DER content keeps its 00)
//   no_aki          a self-signed leaf without AKI has no certID
//   renew_fallback  without ARI, renewal is two thirds into the life
//   expired         a certificate past its notAfter is due at once

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/encode.nu`
$ `stdlib/std/hash_sha256.nu`
$ `stdlib/std/ecdsa_p256.nu`
$ `stdlib/std/x509.nu`
$ `stdlib/std/x509_gen.nu`
$ `stdlib/ext/json.nu`
$ `stdlib/ext/http.nu`
$ `stdlib/ext/acme.nu`

@ chk s label b ok → b {
    ( nurl_print label )
    ( nurl_print ? ok ` ok\n` ` FAIL\n` )
    ^ ok
}

@ leaf_pem → s {
    ^ `-----BEGIN CERTIFICATE-----
MIIBcjCCARegAwIBAgIFAIdlQyEwCgYIKoZIzj0EAwIwEjEQMA4GA1UEAwwHVGVz
dC1DQTAeFw0yNjEyMTMxNjQ2MDFaFw0yNjEyMjIxNjQ2MDFaMBQxEjAQBgNVBAMM
CWxlYWYudGVzdDBZMBMGByqGSM49AgEGCCqGSM49AwEHA0IABKV4w0aruJsqV54/
mWAnHzqaB3PlFUm19pEo95BjjmsYPOIZq7DV08cyUHcuQHKjtb4WMl4V6iGlO2j+
u87sALujWDBWMB8GA1UdIwQYMBaAFCxqxNsAtNoV5OxptOn+meyRmsKeMBQGA1Ud
EQQNMAuCCWxlYWYudGVzdDAdBgNVHQ4EFgQUas63+5MqRtlFhyU6FkFuJnwSyQ0w
CgYIKoZIzj0EAwIDSQAwRgIhAMKvo1IhGGQ7X8JkXGxW5BIZ09G53wWn/4YTQ7xu
O/lPAiEA57YbKjIVdty8+uAn5n+Ai76R/MVvvflXtATtiCxv/jU=
-----END CERTIFICATE-----
`
}

// The part of a flattened JWS named `key`, decoded from base64url.
@ jws_part Json j s key → ( Vec u ) {
    ^ ?? ( json_obj_get j key ) {
        T v → ?? ( b64_url_decode_vec ( json_str_data v ) ) { T b → b F _ → ( vec_new [u] ) }
        F → ( vec_new [u] )
    }
}

@ has s hay s needle → b {
    : String h ( string_from hay )
    ^ ( string_contains h needle )
}

@ main → i {
    : ~ b all T
    : ( Vec u ) one ( vec_new [u] )
    : ~ i k 0
    ~ < k 31 { ( vec_push [u] one # u 0 ) = k + k 1 }
    ( vec_push [u] one # u 1 )
    : ~ Acme a @ Acme { ( string_from `https://ca.test/nonce` ) ( string_from `https://ca.test/acct` ) ( string_from `https://ca.test/order` ) ( string_new ) one ( p256_ecdh_keygen one ) ( string_new ) ( string_from `NONCE1` ) ( http_options_default ) }
    = all & all ( chk `thumbprint     ` ( string_eq ( acme_thumbprint a ) ( string_from `xx0BcA-wMohw8atYDJOe6peGModklG2wRHBlXHMvl0M` ) ) )

    // before an account: the jwk
    : String w1 ( _ac_jws a `https://ca.test/acct` `{"termsOfServiceAgreed":true}` )
    : Json j1 ?? ( json_parse ( string_data w1 ) ) { T x → x F _ → { ( nurl_println `jws not JSON` ) ^ 1 } }
    : String ph1 ( string_from_vec ( jws_part j1 `protected` ) )
    : b h1 & & & & ( has ( string_data ph1 ) `"alg":"ES256"` ) ( has ( string_data ph1 ) `"jwk":{"crv":"P-256","kty":"EC","x":"` )
    ( has ( string_data ph1 ) `"nonce":"NONCE1"` ) ( has ( string_data ph1 ) `"url":"https://ca.test/acct"` ) ! ( has ( string_data ph1 ) `"kid"` )
    // after: the kid, no jwk
    = . a kid ( string_from `https://ca.test/acct/7` )
    : String w2 ( _ac_jws a `https://ca.test/order` `` )
    : Json j2 ?? ( json_parse ( string_data w2 ) ) { T x → x F _ → { ( nurl_println `jws not JSON` ) ^ 1 } }
    : String ph2 ( string_from_vec ( jws_part j2 `protected` ) )
    : b h2 & ( has ( string_data ph2 ) `"kid":"https://ca.test/acct/7"` ) ! ( has ( string_data ph2 ) `"jwk"` )
    = all & all ( chk `jws_header     ` & h1 h2 )

    // the signature: raw r || s over protected.payload
    : String p64 ( string_from ( json_str_data ?? ( json_obj_get j1 `protected` ) { T v → v F → ( json_null ) } ) )
    : String y64 ( string_from ( json_str_data ?? ( json_obj_get j1 `payload` ) { T v → v F → ( json_null ) } ) )
    : String input ( string_clone p64 )
    ( string_push_str input `.` )
    ( string_append input y64 )
    : ( Vec u ) sig ( jws_part j1 `signature` )
    : b sig_ok & == ( vec_len [u] sig ) 64 ( ecdsa_p256_verify . a point ( bytes_slice sig 0 32 ) ( bytes_slice sig 32 64 ) ( sha256_pure ( slice_to_vec [u] ( string_bytes input ) ) ) )
    = all & all ( chk `jws_signature  ` sig_ok )
    = all & all ( chk `post_as_get    ` & == ( vec_len [u] ( jws_part j2 `payload` ) ) 0 ?? ( json_obj_get j2 `payload` ) { T v → == 0 ( nurl_str_len ( json_str_data v ) ) F → F } )

    = all & all ( chk `cert_id        ` ( string_eq ( acme_cert_id ( leaf_pem ) ) ( string_from `LGrE2wC02hXk7Gm06f6Z7JGawp4.AIdlQyE` ) ) )
    : X509SelfSigned ss ( x509_selfsigned_p256 `self.test` 9 )
    = all & all ( chk `no_aki         ` == ( string_len ( acme_cert_id ( string_data . ss cert_pem ) ) ) 0 )

    // no renewalInfo in the directory: two thirds of 9 days after notBefore
    : i at ( acme_renewal_at a ( leaf_pem ) 0 )
    // notBefore 2026-12-13T16:46:01Z = 1797180361
    : b rf == at + 1797180361 518400
    = all & all ( chk `renew_fallback ` rf )
    // notAfter is 9 days after notBefore: a second later it is due then
    : i late + + 1797180361 777600 1
    = all & all ( chk `expired        ` == ( acme_renewal_at a ( leaf_pem ) late ) late )
    ^ ? all 0 1
}
