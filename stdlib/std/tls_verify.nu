// stdlib/std/tls_verify.nu — TLS 1.3 certificate verification.
//
// Ties the pure-NURL X.509 parser and RSA/ECDSA verifiers into a real
// "verify-full": it checks the server's CertificateVerify signature,
// walks the presented chain (each cert signed by the next), anchors the
// top to a certificate in the system trust store (a PEM bundle; on
// Windows, which keeps none, the system's chain engine), enforces the
// validity window, and matches the hostname against the leaf SANs. No
// OpenSSL.
//
//   ( tls_cert_verify cert_msg cv_scheme cv_sig th_cert hostname ) → i
//     0 ok · 1 no certs · 2 parse · 3 CertVerify · 4 chain link
//     5 no trust anchor · 6 anchor sig · 7 hostname · 8 expired
//     9 unsupported algorithm · 10 chain too long / issuer not a CA
//     11 leaf EKU not serverAuth · 12 CA lacks keyCertSign
//     13 pathLenConstraint exceeded · 14 name-chaining mismatch
//   (callers treat any non-zero as failure; codes are for diagnostics.)
//
//   ( tls_roots_pem pem ) → !TlsRoots TlsRootsErr   a program's own roots, for
//   tls_cert_verify_as and std/tls.nu's TlsClient

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/encode.nu`
$ `stdlib/std/hash_sha256.nu`
$ `stdlib/std/hash_sha512.nu`
$ `stdlib/std/mldsa.nu`
$ `stdlib/std/rsa.nu`
$ `stdlib/std/ecdsa_p256.nu`
$ `stdlib/std/x509.nu`

@ __v_bget ( Vec u ) v i k → i {
    ?? ( vec_get [u] v k ) { T x → ^ # i x F _ → ^ -1 }
}

// Big-endian integer of n bytes.
@ __v_int ( Vec u ) v i off i n → i {
    : ~ i acc 0
    : ~ i k 0
    ~ < k n { = acc | << acc 8 ( __v_bget v + off k ) = k + k 1 }
    ^ acc
}

// A DER ECDSA signature as r‖s: std/x509's strict decoder (one
// encoding per signature — trailing bytes, BER lengths, wrong tags,
// negative or padded INTEGERs are refused), empty otherwise.
@ __v_ecdsa_rs ( Vec u ) sig → ( Vec u ) { ^ ( der_ecdsa_sig_rs sig 32 ) }

@ __v_ecdsa_rs96 ( Vec u ) sig → ( Vec u ) { ^ ( der_ecdsa_sig_rs sig 48 ) }

// Verify `sig` over `msg` using issuer `iss` and the given algorithm code
// (1 rsa_pkcs1_sha256 · 4 ecdsa_p256_sha256 · 6 rsa_pss_sha256).
// alg codes match x509 sig_alg: 1 rsa_pkcs1_sha256 · 2 _sha384 · 3 _sha512
// · 4 ecdsa_p256_sha256 · 5 ecdsa_p384_sha384 · 6 rsa_pss_sha256.
@ __v_sig_check X509 iss i alg ( Vec u ) sig ( Vec u ) msg → b {
    : ~ b ok F
    // L1/L3: refuse RSA keys below 2048 bits (256-byte modulus). A 512/768-bit
    // CA or leaf is forgeable and has no place in a modern chain.
    ? & == . iss key_alg 1 < ( vec_len [u] . iss rsa_n ) 256 { ^ F } {}
    // RSA PKCS#1 v1.5, hash per alg.
    ? & == . iss key_alg 1 == alg 1 {
        : ( Vec u ) h ( sha256_pure msg )
        : ( Vec u ) di ( rsa_di_sha256 )
        = ok ( rsa_pkcs1_verify . iss rsa_n . iss rsa_e sig di h )
    } {}
    ? & == . iss key_alg 1 == alg 2 {
        : ( Vec u ) h ( sha384_pure msg )
        : ( Vec u ) di ( rsa_di_sha384 )
        = ok ( rsa_pkcs1_verify . iss rsa_n . iss rsa_e sig di h )
    } {}
    ? & == . iss key_alg 1 == alg 3 {
        : ( Vec u ) h ( sha512_pure msg )
        : ( Vec u ) di ( rsa_di_sha512 )
        = ok ( rsa_pkcs1_verify . iss rsa_n . iss rsa_e sig di h )
    } {}
    ? & == . iss key_alg 1 == alg 6 {
        : ( Vec u ) h ( sha256_pure msg )
        = ok ( rsa_pss_verify_sha256 . iss rsa_n . iss rsa_e sig h )
    } {}
    // ML-DSA. Unlike every branch above, nothing is hashed here first:
    // ML-DSA takes the message and does its own hashing internally, so
    // `msg` goes in whole. The scheme code has to agree with the key's
    // parameter set — a certificate carrying an ML-DSA-65 key cannot
    // produce an ML-DSA-44 signature, and accepting a mismatch would let
    // a peer pick the weakest set regardless of the key it presented.
    ? & == . iss key_alg 4 & >= alg 8 <= alg 10 {
        : i want ? == alg 8 44 ? == alg 9 65 87
        ? == . iss ec_curve want {
            // The context string is empty in TLS, per the draft.
            : ( Vec u ) ctx ( vec_new [u] )
            = ok ( mldsa_verify want . iss ec_point msg ctx sig )
        } {}
    } {}

    // ECDSA P-256/SHA-256 and P-384/SHA-384.
    ? & == . iss key_alg 2 == alg 4 {
        : ( Vec u ) h ( sha256_pure msg )
        : ( Vec u ) rs ( __v_ecdsa_rs sig )
        ? == ( vec_len [u] rs ) 64 {
            : ( Vec u ) r ( bytes_slice rs 0 32 )
            : ( Vec u ) s ( bytes_slice rs 32 64 )
            = ok ( ecdsa_p256_verify . iss ec_point r s h )
        } {}
    } {}
    ? & == . iss key_alg 2 == alg 5 {
        : ( Vec u ) h ( sha384_pure msg )
        : ( Vec u ) rs ( __v_ecdsa_rs96 sig )
        ? == ( vec_len [u] rs ) 96 {
            : ( Vec u ) r ( bytes_slice rs 0 48 )
            : ( Vec u ) s ( bytes_slice rs 48 96 )
            = ok ( ecdsa_p384_verify . iss ec_point r s h )
        } {}
    } {}
    ^ ok
}

// Map a TLS 1.3 SignatureScheme to our algorithm code (0 = unsupported).
@ __v_scheme_alg i scheme → i {
    ? == scheme 2052 { ^ 6 } {}  // 0x0804 rsa_pss_rsae_sha256
    ? == scheme 1027 { ^ 4 } {}  // 0x0403 ecdsa_secp256r1_sha256
    ? == scheme 1283 { ^ 5 } {}  // 0x0503 ecdsa_secp384r1_sha384
    ? == scheme 1025 { ^ 1 } {}  // 0x0401 rsa_pkcs1_sha256
    ? == scheme 1281 { ^ 2 } {}  // 0x0501 rsa_pkcs1_sha384
    ? == scheme 1537 { ^ 3 } {}  // 0x0601 rsa_pkcs1_sha512
    // ML-DSA (draft-ietf-tls-mldsa). No hash is named because ML-DSA
    // signs the message itself — the scheme code is the whole story.
    ? == scheme 2308 { ^ 8 } {}  // 0x0904 mldsa44
    ? == scheme 2309 { ^ 9 } {}  // 0x0905 mldsa65
    ? == scheme 2310 { ^ 10 } {}  // 0x0906 mldsa87
    ^ 0
}

// An all-zero X509 with .ok = F.
@ __v_x509_none → X509 {
    ^ @ X509 {
        ( vec_new [u] ) 0 ( vec_new [u] ) 0 ( vec_new [u] ) ( vec_new [u] )
        ( vec_new [u] ) 0 ( vec_new [u] ) ( vec_new [u] ) ( vec_new [String] ) 0 0 F
        -1 F F F F ( vec_new [String] ) F
    }
}

// Current time as YYYYMMDDHHMMSS (matches x509 not_before/not_after).
@ __v_now → i {
    : Time t ( time_now )
    ^ + + + + + * . t year 10000000000 * . t month 100000000 * . t day 1000000 * . t hour 10000 * . t min 100 . t sec
}

// Build the TLS 1.3 server CertificateVerify signed content:
// 64×0x20 || "TLS 1.3, server CertificateVerify" || 0x00 || transcript-hash.
@ __v_cv_content ( Vec u ) th → ( Vec u ) {
    : ( Vec u ) m ( vec_with_cap [u] 130 )
    : ~ i i 0
    ~ < i 64 { ( vec_push [u] m # u 32 ) = i + i 1 }
    ( bytes_extend_str m `TLS 1.3, server CertificateVerify` )
    ( vec_push [u] m # u 0 )
    ( bytes_extend_bytes m th )
    ^ m
}

// Collect (start,len) of each certificate DER inside a Certificate
// handshake message into parallel arrays. Returns the count. `is12`
// selects the TLS 1.2 layout (no request-context byte, no per-cert
// extensions) vs the TLS 1.3 layout.
@ __v_certlist ( Vec u ) msg i is12 ( Vec i ) starts ( Vec i ) lens → i {
    // 1.3: [4]ctxlen ctx... list_len(3) [cert_len(3) cert ext_len(2) ext]
    // 1.2:               list_len(3) [cert_len(3) cert]
    : ~ i p ? == is12 1 4 + 5 ( __v_bget msg 4 )
    : i listend + + p 3 ( __v_int msg p 3 )
    = p + p 3
    : ~ i count 0
    ~ < p listend {
        : i clen ( __v_int msg p 3 )
        ( vec_push [i] starts + p 3 )
        ( vec_push [i] lens clen )
        = count + count 1
        ? == is12 1 {
            = p + + p 3 clen
        } {
            : i extlen ( __v_int msg + + p 3 clen 2 )
            = p + + + p 3 clen + 2 extlen
        }
    }
    ^ count
}

// Two certs share the same public key (same trust anchor identity)?
@ __v_pubkey_eq X509 a X509 b → b {
    ? != . a key_alg . b key_alg { ^ F } {}
    ? == . a key_alg 1 { ^ & ( bytes_eq . a rsa_n . b rsa_n ) ( bytes_eq . a rsa_e . b rsa_e ) } {}
    ? == . a key_alg 2 { ^ ( bytes_eq . a ec_point . b ec_point ) } {}
    ? == . a key_alg 3 { ^ ( bytes_eq . a ec_point . b ec_point ) } {}
    // ML-DSA: the parameter set, and the key.
    ? == . a key_alg 4 { ^ & == . a ec_curve . b ec_curve ( bytes_eq . a ec_point . b ec_point ) } {}
    ^ F
}

// A CA's certificate for itself, a new key signed with the old one: a path
// length does not count it (RFC 5280 §4.2.1.9).
@ __v_self_issued X509 c → b { ^ ( bytes_eq . c issuer . c subject ) }

// May the trusted certificate `c` sign with `below` certificates of CAs, those
// self-issued not counted, between it and the server's own? What the chain shows of it does not count: whoever
// has its key can make a certificate that says otherwise.
@ __v_may_sign X509 c i below → b {
    ? | ! . c is_ca ! ( __v_in_validity c ) { ^ F } {}
    ? & . c has_ku ! . c ku_cert_sign { ^ F } {}
    ^ | < . c path_len 0 >= . c path_len below
}

// Does the trusted certificate `c` anchor `top`: the server's own (`below` -1),
// or a CA's with `below` others under it, counted as above? Either (a) it is `top`, or, above the server's own,
// has its subject and public key (top is a trusted root, possibly a
// cross-signed variant); or (b) its subject is `top`'s issuer and it validly
// signed `top` (root not sent in the chain).
@ __v_anchors X509 c X509 top i below → b {
    ? & ( bytes_eq . c subject . top subject ) ( __v_pubkey_eq c top ) {
        // (The server's own has to be the very one: its names are in it.)
        ? ? < below 0 ( bytes_eq . c tbs . top tbs ) ( __v_may_sign c below ) { ^ T } {}
    } {}
    : i under ? | < below 0 ! ( __v_self_issued top ) + below 1 below
    ? & ( bytes_eq . c subject . top issuer ) ( __v_may_sign c under ) { ^ ( __v_sig_check c . top sig_alg . top sig . top tbs ) } {}
    ^ F
}

// The next certificate of a PEM bundle, from `p` on: where to go on after
// it (-1: there is none), and the certificate, `ok` F when it does not parse.
: PemCert { i next X509 cert }

@ __v_next_cert ( Vec u ) bundle i p → PemCert {
    : i bs ( __v_find_str bundle p `-----BEGIN CERTIFICATE-----` )
    ? < bs 0 { ^ @ PemCert { -1 ( __v_x509_none ) } } {}
    : i from + bs ( nurl_str_len `-----BEGIN CERTIFICATE-----` )
    : i es ( __v_find_str bundle from `-----END CERTIFICATE-----` )
    ? < es 0 { ^ @ PemCert { -1 ( __v_x509_none ) } } {}
    : ( Vec u ) der ( __v_pem_block bundle from es )
    ^ @ PemCert { + es ( nurl_str_len `-----END CERTIFICATE-----` ) ( x509_parse der ) }
}

// Is the top presented cert anchored to the system trust store? Scans the
// PEM bundle once.
@ __v_anchor_ok X509 top i below → b {
    : ( Vec u ) bundle ( __v_load_bundle )
    : ~ i p 0
    ~ >= p 0 {
        : PemCert e ( __v_next_cert bundle p )
        ? & . . e cert ok ( __v_anchors . e cert top below ) { ^ T } {}
        = p . e next
    }
    ^ F
}

// The certificates a program trusts in place of the system's: a private
// CA's, or a server's own. Read once, shared by every connection.
: TlsRoots { ( Arc ( Vec X509 ) ) certs }

: | TlsRootsErr { TlsNoRoots }

// Trust the certificates of a PEM bundle, and no others; those that do not
// parse are left out. An error when that leaves none: a file that is not what
// it should be is not to be taken for "the system's, as usual", which is what
// an empty option means to the client.
@ tls_roots_pem ( Vec u ) pem → !TlsRoots TlsRootsErr {
    : ( Vec X509 ) certs ( vec_new [X509] )
    : ~ i p 0
    ~ >= p 0 {
        : PemCert e ( __v_next_cert pem p )
        = p . e next
        ? . . e cert ok { ( vec_push [X509] certs . e cert ) } {}
    }
    ? == ( vec_len [X509] certs ) 0 { ^ @ !TlsRoots TlsRootsErr { F # TlsRootsErr TlsNoRoots } } {}
    ^ @ !TlsRoots TlsRootsErr { T @ TlsRoots { ( arc_new [( Vec X509 )] certs ) } }
}

@ TlsRoots_share TlsRoots r → TlsRoots { ^ @ TlsRoots { ( arc_clone [( Vec X509 )] . r certs ) } }

@ __v_rooted TlsRoots r X509 top i below → b {
    : ( Vec X509 ) certs ( arc_get [( Vec X509 )] . r certs )
    ~ c certs { ? ( __v_anchors c top below ) { ^ T } {} }
    ^ F
}

@ __v_own_root ? TlsRoots roots X509 c i below → b { ^ ?? roots { T r → ( __v_rooted r c below ) F → F } }

// Decode the base64 between two PEM markers into DER.
@ __v_pem_block ( Vec u ) bundle i b64start i end → ( Vec u ) {
    : String b64 ( string_new )
    : ~ i i b64start
    ~ < i end {
        : i ch ( __v_bget bundle i )
        ? & != ch 10 != ch 13 { ( string_push_char b64 ch ) } {}
        = i + i 1
    }
    : ( Vec u ) der ?? ( b64_decode_vec ( string_data b64 ) ) { T v → v F _ → ( vec_new [u] ) }
    ^ der
}

// First index of literal `needle` in `hay` at/after `from`, or -1.
@ __v_find_str ( Vec u ) hay i from s needle → i {
    : i hn ( vec_len [u] hay )
    : i nn ( nurl_str_len needle )
    ? == nn 0 { ^ from } {}
    : ~ i i from
    ~ <= + i nn hn {
        : ~ b m T
        : ~ i j 0
        ~ & m < j nn { ? != ( __v_bget hay + i j ) ( nurl_str_at needle nn j ) { = m F } {} = j + j 1 }
        ? m { ^ i } {}
        = i + i 1
    }
    ^ -1
}

// Read the CA bundle: SSL_CERT_FILE if set, else the first existing
// well-known system path.
//
// SSL_CERT_FILE is the de-facto override every mainstream TLS consumer
// honors (OpenSSL, curl, Go, Python, ...), and without it there was no
// way to anchor verify-full to anything but the distribution's bundle —
// a private CA or a test root meant editing /etc/ssl or giving up on
// verification entirely. OpenSSL semantics: when set, the file REPLACES
// the system bundle rather than extending it, and a path that does not
// read yields an empty store — verification then fails with "no trust
// anchor", which is loud, rather than silently falling back to a bundle
// the caller asked to override.
@ __v_load_bundle → ( Vec u ) {
    : s ov ( getenv `SSL_CERT_FILE` )
    ? != # i ov 0 {
        ? > ( nurl_str_len ov ) 0 { ^ ( __v_read_or_empty ov ) } {}
    } {}
    : ( Vec u ) r1 ( __v_read_or_empty `/etc/ssl/certs/ca-certificates.crt` )
    ? > ( vec_len [u] r1 ) 0 { ^ r1 } {}
    : ( Vec u ) r2 ( __v_read_or_empty `/etc/pki/tls/certs/ca-bundle.crt` )
    ? > ( vec_len [u] r2 ) 0 { ^ r2 } {}
    : ( Vec u ) r3 ( __v_read_or_empty `/etc/ssl/cert.pem` )
    ^ r3
}

@ __v_read_or_empty s path → ( Vec u ) {
    ^ ?? ( read_file_bytes path ) { T v → v F _ → ( vec_new [u] ) }
}

@ __v_in_validity X509 c → b {
    : i now ( __v_now )
    ^ & >= now . c not_before <= now . c not_after
}

// Top-level certificate verification (see header for return codes).
// Chain-only verification (no CertificateVerify): hostname + validity +
// chain links + trust anchor. Shared by the TLS 1.3 and 1.2 paths. Same
// return codes as tls_cert_verify (0 ok).
@ tls_chain_verify ( Vec u ) cert_msg i is12 s hostname → i {
    ^ ( tls_chain_verify_as cert_msg is12 hostname T @ ?TlsRoots { F } )
}

// tls_chain_verify against `roots` in place of the system's trust store, when
// there are any; and without the host name unless `named`.
@ tls_chain_verify_as ( Vec u ) cert_msg i is12 s hostname b named ? TlsRoots roots → i {
    : ( Vec i ) starts ( vec_new [i] )
    : ( Vec i ) lens ( vec_new [i] )
    : i count ( __v_certlist cert_msg is12 starts lens )
    ? == count 0 { ^ 1 } {}
    // Bound the presented chain length (defence against pathological inputs).
    ? > count 16 { ^ 10 } {}

    : ~ i rc 0
    : i ls ?? ( vec_get [i] starts 0 ) { T x → x F _ → 0 }
    : i ll ?? ( vec_get [i] lens 0 ) { T x → x F _ → 0 }
    : ( Vec u ) leafder ( bytes_slice cert_msg ls + ls ll )
    : X509 leaf ( x509_parse leafder )
    ? ! . leaf ok { = rc 2 } {}

    // Hostname + leaf validity.
    ? & named == rc 0 { ? ! ( x509_matches_host leaf hostname ) { = rc 7 } {} } {}
    ? == rc 0 { ? ! ( __v_in_validity leaf ) { = rc 8 } {} } {}
    // If the leaf carries an EKU, it MUST assert serverAuth (or anyEKU): a
    // cert issued for clientAuth / e-mail / code-signing must not be accepted
    // as a TLS server certificate.
    ? == rc 0 { ? & . leaf has_eku ! . leaf eku_server { = rc 11 } {} } {}

    // Chain links: cert[i] signed by cert[i+1]. Roots of the caller's own end
    // the chain at the first certificate they anchor, whatever the server
    // sent after it: the leaf itself may be the root.
    : ~ b rooted & == rc 0 ( __v_own_root roots leaf -1 )
    : ~ i below 0  // CAs under the one that signs, those self-issued not counted
    : ~ i li 0
    ~ & & == rc 0 ! rooted < li - count 1 {
        : i cs ?? ( vec_get [i] starts li ) { T x → x F _ → 0 }
        : i cl ?? ( vec_get [i] lens li ) { T x → x F _ → 0 }
        : i is2 ?? ( vec_get [i] starts + li 1 ) { T x → x F _ → 0 }
        : i il ?? ( vec_get [i] lens + li 1 ) { T x → x F _ → 0 }
        : ( Vec u ) cder ( bytes_slice cert_msg cs + cs cl )
        : ( Vec u ) ider ( bytes_slice cert_msg is2 + is2 il )
        : X509 child ( x509_parse cder )
        : X509 issuer ( x509_parse ider )
        ? | ! . child ok ! . issuer ok { = rc 2 } {
            ? ! ( __v_in_validity issuer ) { = rc 8 } {}
            // C1: every signing (issuer) cert MUST be a CA — basicConstraints
            // cA:TRUE. Without this, any leaf cert can mint certs for any host.
            ? & == rc 0 ! . issuer is_ca { = rc 10 } {}
            // H4: if the CA declares a keyUsage, it MUST assert keyCertSign.
            ? & == rc 0 & . issuer has_ku ! . issuer ku_cert_sign { = rc 12 } {}
            // M2: pathLenConstraint — a present one must allow at least as many
            // intermediate CAs as sit below `issuer` (among cert[1..li]).
            ? & > li 0 ! ( __v_self_issued child ) { = below + below 1 } {}
            ? & == rc 0 & >= . issuer path_len 0 < . issuer path_len below { = rc 13 } {}
            // L9: name chaining — child.issuer DN must equal issuer.subject DN.
            ? & == rc 0 ! ( bytes_eq . child issuer . issuer subject ) { = rc 14 } {}
            ? & == rc 0 ! ( __v_sig_check issuer . child sig_alg . child sig . child tbs ) { = rc 4 } {}
            ? == rc 0 { = rooted ( __v_own_root roots issuer below ) } {}
        }
        = li + li 1
    }

    // Without roots of the caller's own, the system trust store anchors the
    // top one.
    ? & == rc 0 ! rooted {
        : i ts ?? ( vec_get [i] starts - count 1 ) { T x → x F _ → 0 }
        : i tl ?? ( vec_get [i] lens - count 1 ) { T x → x F _ → 0 }
        : ( Vec u ) tder ( bytes_slice cert_msg ts + ts tl )
        : X509 top ( x509_parse tder )
        = rooted ?? roots {
            T _ → F
            F → | ( __v_anchor_ok top ? == count 1 -1 below ) ( __v_sys_trusts cert_msg starts lens count )
        }
        ? ! rooted { = rc 5 } {}
    } {}

    ^ rc
}

// The operating system's own chain verifier (runtime_ffi.c §14a): 1
// trusted, 0 not, -1 where the system has none (everywhere but Windows).
& `c` @ nurl_sys_chain_trusted *u chain i len → i

// Does the operating system trust the presented chain? The second source
// of anchors, after the PEM bundle. Windows keeps no bundle: its
// certificate store holds only the roots this machine has needed so far,
// and its chain engine fetches any other trusted root on demand, so there
// the anchor question can only be asked of that engine. Never consulted
// when SSL_CERT_FILE is set — that file replaces the system's trust, it
// does not extend it.
@ __v_sys_trusts ( Vec u ) cert_msg ( Vec i ) starts ( Vec i ) lens i count → b {
    : s ov ( getenv `SSL_CERT_FILE` )
    ? != # i ov 0 {
        ? > ( nurl_str_len ov ) 0 { ^ F } {}
    } {}
    : ( Vec u ) chain ( vec_new [u] )
    : ~ i k 0
    ~ < k count {
        : i cs ?? ( vec_get [i] starts k ) { T x → x F _ → 0 }
        : i cl ?? ( vec_get [i] lens k ) { T x → x F _ → 0 }
        : ( Vec u ) der ( bytes_slice cert_msg cs + cs cl )
        ( bytes_extend_bytes chain der )
        = k + k 1
    }
    ^ == ( nurl_sys_chain_trusted # *u ( vec_data [u] chain ) ( vec_len [u] chain ) ) 1
}

// The leaf certificate (DER) of a Certificate message; empty when it has none.
@ tls_leaf_der ( Vec u ) cert_msg i is12 → ( Vec u ) {
    : ( Vec i ) starts ( vec_new [i] )
    : ( Vec i ) lens ( vec_new [i] )
    ? == ( __v_certlist cert_msg is12 starts lens ) 0 { ^ ( vec_new [u] ) } {}
    : i at ( vec_at [i] starts 0 )
    ^ ( bytes_slice cert_msg at + at ( vec_at [i] lens 0 ) )
}

// Leaf public key (parsed) from a Certificate message — for verifying the
// TLS 1.2 ServerKeyExchange signature.
@ tls_leaf_cert ( Vec u ) cert_msg i is12 → X509 {
    : ( Vec u ) der ( tls_leaf_der cert_msg is12 )
    ? == ( vec_len [u] der ) 0 { ^ ( __v_x509_none ) } {}
    ^ ( x509_parse der )
}

// Verify a signature with the leaf's public key under a TLS SignatureScheme
// (the TLS 1.2 ServerKeyExchange check). 0 ok · 9 unsupported · 3 bad sig.
@ tls12_ske_verify X509 leaf i scheme ( Vec u ) sig ( Vec u ) signed → i {
    : i alg ( __v_scheme_alg scheme )
    ? == alg 0 { ^ 9 } {}
    ? ( __v_sig_check leaf alg sig signed ) { ^ 0 } {}
    ^ 3
}

// The CertificateVerify signature alone: does the leaf's key actually
// sign this handshake?
//
// Split out from `tls_cert_verify` because it answers a different
// question from chain and hostname validation, and callers that pin a
// key or trust a private root need this half without the other. It is
// also the half that proves possession — a certificate anyone can copy
// says nothing until its key signs the transcript.
@ tls_cv_verify ( Vec u ) cert_msg i cv_scheme ( Vec u ) cv_sig ( Vec u ) th_cert → b {
    : X509 leaf ( tls_leaf_cert cert_msg 0 )
    ? ! . leaf ok { ^ F } {}
    : i alg ( __v_scheme_alg cv_scheme )
    ? == alg 0 { ^ F } {}
    : ( Vec u ) content ( __v_cv_content th_cert )
    : b cvok ( __v_sig_check leaf alg cv_sig content )
    ^ cvok
}

@ tls_cert_verify ( Vec u ) cert_msg i cv_scheme ( Vec u ) cv_sig ( Vec u ) th_cert s hostname → i {
    ^ ( tls_cert_verify_as cert_msg cv_scheme cv_sig th_cert hostname T @ ?TlsRoots { F } )
}

// tls_cert_verify with the roots and the name as in tls_chain_verify_as.
@ tls_cert_verify_as ( Vec u ) cert_msg i cv_scheme ( Vec u ) cv_sig ( Vec u ) th_cert s hostname b named ? TlsRoots roots → i {
    : X509 leaf ( tls_leaf_cert cert_msg 0 )
    ? ! . leaf ok { ^ 2 } {}
    : i alg ( __v_scheme_alg cv_scheme )
    ? == alg 0 { ^ 9 } {}
    ? ! ( tls_cv_verify cert_msg cv_scheme cv_sig th_cert ) { ^ 3 } {}
    // Hostname + chain + anchor.
    ^ ( tls_chain_verify_as cert_msg 0 hostname named roots )
}
