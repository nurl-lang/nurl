// stdlib/std/x509.nu — a focused pure-NURL X.509 / DER parser.
//
// Not a general ASN.1 library: it walks a DER-encoded certificate and
// pulls out exactly what certificate-chain verification needs — the raw
// TBSCertificate bytes (what the issuer signed), the signature algorithm
// and value, the subject public key (RSA modulus/exponent or EC point),
// validity window, subject/issuer names, the SAN dNSNames, and the CA
// flag. No OpenSSL.
//
//   ( x509_parse der ) → X509      (.ok = F on malformed input)
//   ( x509_name_eq a b ) → b       two distinguished names are the same name
//
// Signature/key algorithm codes (sig_alg / key_alg):
//   sig_alg: 1 rsa_pkcs1_sha256  2 _sha384  3 _sha512
//            4 ecdsa_sha256      5 ecdsa_sha384
//            6 rsa_pss           7 ed25519     0 unknown
//   key_alg: 1 RSA  2 EC  3 Ed25519  4 ML-DSA  0 unknown
//
// Ed25519 and ML-DSA both keep their raw public key in `ec_point` — the
// field is "the key bytes that are not an RSA modulus", not specifically
// an EC point. For ML-DSA, `ec_curve` carries the parameter set (44, 65
// or 87), which the key length also determines but which is cheaper to
// read back than to re-derive.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/utf8.nu`

@ __x509_bget ( Vec u ) v i k → i {
    ?? ( vec_get [u] v k ) { T x → ^ # i x F _ → ^ -1 }
}

// A DER element: tag, header length, content length, content start. The
// element spans [pos, start+len).
: DerTlv { i tag i hdr i len i start i ok }

@ der_at ( Vec u ) b i pos → DerTlv {
    : i n ( vec_len [u] b )
    ? > + pos 2 n { ^ @ DerTlv { 0 0 0 0 0 } } {}
    : i tag ( __x509_bget b pos )
    : i l0 ( __x509_bget b + pos 1 )
    ? < l0 128 {
        : i start + pos 2
        ? > + start l0 n { ^ @ DerTlv { 0 0 0 0 0 } } {}
        ^ @ DerTlv { tag 2 l0 start 1 }
    } {}
    : i nb & l0 127
    ? | == nb 0 > nb 4 { ^ @ DerTlv { 0 0 0 0 0 } } {}
    : ~ i len 0
    : ~ i k 0
    ~ < k nb { = len | << len 8 ( __x509_bget b + + pos 2 k ) = k + k 1 }
    : i hdr + 2 nb
    : i start + pos hdr
    ? > + start len n { ^ @ DerTlv { 0 0 0 0 0 } } {}
    ^ @ DerTlv { tag hdr len start 1 }
}

// First child of a constructed element.
@ _der_child ( Vec u ) b DerTlv t → DerTlv { ^ ( der_at b . t start ) }

// Next sibling after element `t`.
@ _der_next ( Vec u ) b DerTlv t → DerTlv { ^ ( der_at b + . t start . t len ) }

// Raw bytes of the whole element (tag..end).
@ __der_elem_bytes ( Vec u ) b DerTlv t → ( Vec u ) {
    ^ ( bytes_slice b - . t start . t hdr + . t start . t len )
}

// Content bytes of the element.
@ _der_content ( Vec u ) b DerTlv t → ( Vec u ) {
    ^ ( bytes_slice b . t start + . t start . t len )
}

// INTEGER content as an unsigned magnitude: drop DER's leading sign
// byte(s) so the byte length equals the true modulus/exponent size.
@ _der_uint ( Vec u ) b DerTlv t → ( Vec u ) {
    : ~ i s . t start
    : i end + . t start . t len
    ~ & < s - end 1 == ( __x509_bget b s ) 0 { = s + s 1 }
    ^ ( bytes_slice b s end )
}

// ── strict DER for ECDSA signatures ───────────────────────────────────
// der_at reads BER as well as DER (a long-form length for a short value,
// leading zero length bytes) and checks nothing about what follows an
// element. That is enough to walk a certificate whose bytes are hashed
// as they stand, but not for a signature: three lax decoders accepted an
// ECDSA-Sig-Value with bytes after the SEQUENCE, a wrong tag, a non-
// minimal or negative INTEGER, so one signature had many encodings, and
// all 310 invalid cases of Wycheproof's DER file ran through them
// (Agora #217). der_ecdsa_sig_rs is the one decoder they share now.

// One TLV at `pos`, ending no later than `end`, in strict DER: a definite
// length in its minimal form — the short form below 128, the long form
// with no leading zero byte and a value of at least 128. ok = 0 otherwise.
@ __der_strict_at ( Vec u ) b i pos i end → DerTlv {
    ? > + pos 2 end { ^ @ DerTlv { 0 0 0 0 0 } } {}
    : i tag ( __x509_bget b pos )
    : i l0 ( __x509_bget b + pos 1 )
    ? < l0 128 {
        : i start + pos 2
        ? > + start l0 end { ^ @ DerTlv { 0 0 0 0 0 } } {}
        ^ @ DerTlv { tag 2 l0 start 1 }
    } {}
    : i nb & l0 127
    ? | | == nb 0 > nb 4 > + + pos 2 nb end { ^ @ DerTlv { 0 0 0 0 0 } } {}
    ? == ( __x509_bget b + pos 2 ) 0 { ^ @ DerTlv { 0 0 0 0 0 } } {}
    : ~ i len 0
    : ~ i k 0
    ~ < k nb { = len | << len 8 ( __x509_bget b + + pos 2 k ) = k + k 1 }
    : i start + + pos 2 nb
    ? | < len 128 > + start len end { ^ @ DerTlv { 0 0 0 0 0 } } {}
    ^ @ DerTlv { tag + 2 nb len start 1 }
}

// A DER INTEGER as a non-negative magnitude, left-padded to exactly
// `width` bytes; empty when it is not an INTEGER, is negative (sign bit
// set), carries a superfluous leading zero, or needs more than `width`.
@ __der_uint_fixed ( Vec u ) b DerTlv t i width → ( Vec u ) {
    : ( Vec u ) out ( vec_with_cap [u] width )
    ? | | != . t ok 1 != . t tag 2 == . t len 0 { ^ out } {}
    : ~ i s . t start
    : i end + s . t len
    : i b0 ( __x509_bget b s )
    ? >= b0 128 { ^ out } {}
    ? & == b0 0 > . t len 1 {
        ? < ( __x509_bget b + s 1 ) 128 { ^ out } {}
        = s + s 1
    } {}
    : i mag - end s
    ? > mag width { ^ out } {}
    : ~ i pad - width mag
    ~ > pad 0 { ( vec_push [u] out # u 0 ) = pad - pad 1 }
    ( bytes_extend_bytes out ( bytes_slice b s end ) )
    ^ out
}

// An ECDSA-Sig-Value (RFC 3279 §2.2.3, SEC 1 §C.5) — SEQUENCE { INTEGER
// r, INTEGER s } in strict DER and nothing after it — as r‖s, each
// left-padded to `width` bytes (32 for P-256, 48 for P-384). Empty on
// anything else, so a caller's length check rejects it. The range of r
// and s (1 … n − 1) is the verifier's to check.
@ der_ecdsa_sig_rs ( Vec u ) sig i width → ( Vec u ) {
    : i n ( vec_len [u] sig )
    : DerTlv seq ( __der_strict_at sig 0 n )
    ? | | != . seq ok 1 != . seq tag 48 != + . seq start . seq len n { ^ ( vec_new [u] ) } {}
    : DerTlv ri ( __der_strict_at sig . seq start n )
    ? != . ri ok 1 { ^ ( vec_new [u] ) } {}
    : DerTlv si ( __der_strict_at sig + . ri start . ri len n )
    ? | != . si ok 1 != + . si start . si len n { ^ ( vec_new [u] ) } {}
    : ( Vec u ) r ( __der_uint_fixed sig ri width )
    : ( Vec u ) s ( __der_uint_fixed sig si width )
    ? | != ( vec_len [u] r ) width != ( vec_len [u] s ) width { ^ ( vec_new [u] ) } {}
    ( bytes_extend_bytes r s )
    ^ r
}

// Compare an OID element's content bytes to a hex literal, in lower case.
@ _der_oid_is ( Vec u ) b DerTlv t s hexoid → b {
    : ( Slice u ) d ( slice_from_vec [u] b )
    : ( Slice u ) hex ( slice_of_str hexoid )
    ? | == . t ok 0 != * 2 . t len ( slice_len [u] hex ) { ^ F } {}
    : ~ i k 0
    ~ < k . t len {
        : i byte ( slice_byte d + . t start k )
        ? | != ( slice_byte hex * 2 k ) ( __rand_nibble >> byte 4 )
        != ( slice_byte hex + * 2 k 1 ) ( __rand_nibble & byte 15 ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

: X509 {
    ( Vec u ) tbs
    i sig_alg
    ( Vec u ) sig
    i key_alg
    ( Vec u ) rsa_n
    ( Vec u ) rsa_e
    ( Vec u ) ec_point
    i ec_curve
    ( Vec u ) subject
    ( Vec u ) issuer
    ( Vec String ) sans
    i not_before
    i not_after
    b is_ca
    // BasicConstraints pathLenConstraint: -1 = absent (unbounded), else the
    // max number of intermediate certs that may follow this CA toward the leaf.
    i path_len
    // keyUsage: has_ku = extension present; ku_cert_sign = keyCertSign bit set.
    b has_ku
    b ku_cert_sign
    // extendedKeyUsage: has_eku = present; eku_server = serverAuth or anyEKU.
    b has_eku
    b eku_server
    // iPAddress SANs (context tag [7]), each stored as a lowercase-hex string
    // of the raw 4- or 16-byte address.
    ( Vec String ) ip_sans
    b ok
}

@ __x509_empty → X509 {
    ^ @ X509 {
        ( vec_new [u] ) 0 ( vec_new [u] ) 0 ( vec_new [u] ) ( vec_new [u] )
        ( vec_new [u] ) 0 ( vec_new [u] ) ( vec_new [u] ) ( vec_new [String] ) 0 0 F
        -1 F F F F ( vec_new [String] ) F
    }
}

// Map an AlgorithmIdentifier SEQ (at `alg`) to a sig_alg code.
@ __x509_sigalg ( Vec u ) b DerTlv alg → i {
    : DerTlv oid ( _der_child b alg )
    ? ( _der_oid_is b oid `2a864886f70d01010b` ) { ^ 1 } {}
    ? ( _der_oid_is b oid `2a864886f70d01010c` ) { ^ 2 } {}
    ? ( _der_oid_is b oid `2a864886f70d01010d` ) { ^ 3 } {}
    ? ( _der_oid_is b oid `2a8648ce3d040302` ) { ^ 4 } {}
    ? ( _der_oid_is b oid `2a8648ce3d040303` ) { ^ 5 } {}
    ? ( _der_oid_is b oid `2a864886f70d01010a` ) { ^ 6 } {}
    ? ( _der_oid_is b oid `2b6570` ) { ^ 7 } {}
    // ML-DSA (FIPS 204): 2.16.840.1.101.3.4.3.{17,18,19}. The same OID
    // names the key type and the signature algorithm — there is no
    // separate hash to name, because ML-DSA hashes internally.
    ? ( _der_oid_is b oid `608648016503040311` ) { ^ 8 } {}
    ? ( _der_oid_is b oid `608648016503040312` ) { ^ 9 } {}
    ? ( _der_oid_is b oid `608648016503040313` ) { ^ 10 } {}
    // SLH-DSA (FIPS 205): 2.16.840.1.101.3.4.3.{21,23,25,27,29,31} (SHAKE family)
    ? ( _der_oid_is b oid `608648016503040315` ) { ^ 11 } {}  // slh-dsa-shake-128s
    ? ( _der_oid_is b oid `608648016503040317` ) { ^ 12 } {}  // slh-dsa-shake-128f
    ? ( _der_oid_is b oid `608648016503040319` ) { ^ 13 } {}  // slh-dsa-shake-192s
    ? ( _der_oid_is b oid `60864801650304031b` ) { ^ 14 } {}  // slh-dsa-shake-192f
    ? ( _der_oid_is b oid `60864801650304031d` ) { ^ 15 } {}  // slh-dsa-shake-256s
    ? ( _der_oid_is b oid `60864801650304031f` ) { ^ 16 } {}  // slh-dsa-shake-256f
    ^ 0
}

// Parse YYMMDD…/YYYYMMDD… time content → YYYYMMDDHHMMSS as an integer.
@ __x509_time ( Vec u ) b DerTlv t → i {
    : i tag . t tag
    : ~ i p . t start
    : ~ i year 0
    ? == tag 23 {
        // UTCTime YY -> 2000+YY (or 1900+YY if YY>=50)
        : i yy + * 10 - ( __x509_bget b p ) 48 - ( __x509_bget b + p 1 ) 48
        = year ? >= yy 50 + 1900 yy + 2000 yy
        = p + p 2
    } {
        // GeneralizedTime YYYY
        : ~ i y 0
        : ~ i k 0
        ~ < k 4 { = y + * y 10 - ( __x509_bget b + p k ) 48 = k + k 1 }
        = year y
        = p + p 4
    }
    : ~ i acc year
    : ~ i f 0
    ~ < f 5 {
        : i d + * 10 - ( __x509_bget b p ) 48 - ( __x509_bget b + p 1 ) 48
        = acc + * acc 100 d
        = p + p 2
        = f + f 1
    }
    ^ acc
}

// True if the SAN content bytes contain an embedded NUL (0x00). A dNSName
// like "victim.com\0.attacker.com" would otherwise be truncated to
// "victim.com" by every strlen-based comparison — the classic embedded-NUL
// SAN spoof. Such names are rejected outright (never added to the match set).
@ __x509_has_nul ( Vec u ) b DerTlv e → b {
    : i end + . e start . e len
    : ~ i k . e start
    ~ < k end { ? == ( __x509_bget b k ) 0 { ^ T } {} = k + k 1 }
    ^ F
}

// Lowercase-hex of a SAN element's raw content (used for iPAddress).
@ __x509_hex_content ( Vec u ) b DerTlv e → String {
    : String s ( string_new )
    : i end + . e start . e len
    : ~ i k . e start
    ~ < k end {
        : i byte ( __x509_bget b k )
        ( string_push_char s ( __rand_nibble >> byte 4 ) )
        ( string_push_char s ( __rand_nibble & byte 15 ) )
        = k + k 1
    }
    ^ s
}

@ __rand_nibble i n → i { ^ ? < n 10 + 48 n + 87 n }

// Pull dNSName ([2], 0x82) and iPAddress ([7], 0x87) entries out of a SAN
// extnValue. dNSNames with an embedded NUL are dropped (spoof guard).
@ __x509_sans ( Vec u ) b DerTlv san_seq X509 out → v {
    : ~ DerTlv e ( _der_child b san_seq )
    ~ == . e ok 1 {
        ? == . e tag 130 {  // [2] dNSName, IA5String
            ? ! ( __x509_has_nul b e ) {
                : ( Vec u ) nm ( _der_content b e )
                ( vec_push [String] . out sans ( bytes_to_str nm ) )
            } {}
        } {}
        ? == . e tag 135 {  // [7] iPAddress, OCTET STRING (4 or 16 bytes)
            ? | == . e len 4 == . e len 16 {
                ( vec_push [String] . out ip_sans ( __x509_hex_content b e ) )
            } {}
        } {}
        = e ( _der_next b e )
    }
}

// Scalar results of the extension walk. The SAN / iPAddress lists are
// pushed directly into the X509's vec handles (those are shared by
// reference even though the struct itself is passed by value); the scalar
// flags below CANNOT be set that way — a by-value `= . out is_ca T` would
// mutate a copy and be lost — so they are returned here and merged by the
// caller, which holds the authoritative `out`.
: ExtInfo { b is_ca i path_len b has_ku b ku_cert_sign b has_eku b eku_server }

// Walk extensions to capture SANs (into `out`'s vec handles) and the CA
// flag + pathLen + keyUsage + EKU (returned in ExtInfo).
@ __x509_extensions ( Vec u ) b DerTlv exts X509 out → ExtInfo {
    : ~ ExtInfo ei @ ExtInfo { F -1 F F F F }
    // exts is [3] EXPLICIT; its child is the SEQUENCE OF Extension.
    : DerTlv seq ( _der_child b exts )
    : ~ DerTlv ext ( _der_child b seq )
    ~ == . ext ok 1 {
        : DerTlv oid ( _der_child b ext )
        : b is_san ( _der_oid_is b oid `551d11` )
        : b is_bc ( _der_oid_is b oid `551d13` )
        : b is_ku ( _der_oid_is b oid `551d0f` )
        : b is_eku ( _der_oid_is b oid `551d25` )
        ? | | | is_san is_bc is_ku is_eku {
            // value is the last child (OCTET STRING), after optional critical BOOLEAN
            : ~ DerTlv nxt ( _der_next b oid )
            ? == . nxt tag 1 { = nxt ( _der_next b nxt ) } {}  // skip critical
            // nxt = OCTET STRING extnValue; its content is inner DER
            : DerTlv inner ( der_at b . nxt start )
            ? is_san { ( __x509_sans b inner out ) } {}
            ? is_bc {
                // BasicConstraints ::= SEQ { cA BOOLEAN DEFAULT FALSE,
                //                            pathLenConstraint INTEGER OPTIONAL }
                : DerTlv c0 ( _der_child b inner )
                ? & == . c0 ok 1 == . c0 tag 1 {
                    ? != ( __x509_bget b . c0 start ) 0 { = . ei is_ca T } {}
                    // pathLenConstraint, if present, is the next INTEGER sibling.
                    : DerTlv pl ( _der_next b c0 )
                    ? & == . pl ok 1 == . pl tag 2 {
                        = . ei path_len ( __x509_int_val b pl )
                    } {}
                } {}
            } {}
            ? is_ku {
                // keyUsage extnValue IS a BIT STRING (inner, not a wrapper):
                // content = [unused-bits-count][data…]. keyCertSign is bit 5,
                // i.e. mask 0x04 of the first data byte.
                = . ei has_ku T
                ? & == . inner ok 1 == . inner tag 3 {
                    : i b0 ( __x509_bget b + . inner start 1 )
                    ? != 0 & b0 4 { = . ei ku_cert_sign T } {}
                } {}
            } {}
            ? is_eku {
                // extendedKeyUsage ::= SEQUENCE OF KeyPurposeId (OID).
                = . ei has_eku T
                : ~ DerTlv ku ( _der_child b inner )
                ~ == . ku ok 1 {
                    ? == . ku tag 6 {
                        ? ( _der_oid_is b ku `2b06010505070301` ) { = . ei eku_server T } {}  // serverAuth
                        ? ( _der_oid_is b ku `551d2500` ) { = . ei eku_server T } {}  // anyExtendedKeyUsage
                    } {}
                    = ku ( _der_next b ku )
                }
            } {}
        } {}
        = ext ( _der_next b ext )
    }
    ^ ei
}

// Value of a small (≤ i63) INTEGER element as a non-negative int.
@ __x509_int_val ( Vec u ) b DerTlv t → i {
    : ~ i v 0
    : i end + . t start . t len
    : ~ i k . t start
    ~ < k end { = v | << v 8 & 255 ( __x509_bget b k ) = k + k 1 }
    ^ v
}

@ x509_parse ( Vec u ) der → X509 {
    : X509 out ( __x509_empty )
    : DerTlv cert ( der_at der 0 )
    ? != . cert ok 1 { ^ out } {}
    ? != . cert tag 48 { ^ out } {}

    : DerTlv tbs ( _der_child der cert )
    ? != . tbs ok 1 { ^ out } {}
    = . out tbs ( __der_elem_bytes der tbs )

    // signatureAlgorithm + signatureValue (siblings of tbs)
    : DerTlv sigalg ( _der_next der tbs )
    = . out sig_alg ( __x509_sigalg der sigalg )
    : DerTlv sigbits ( _der_next der sigalg )
    ? == . sigbits tag 3 {
        // BIT STRING: skip the leading "unused bits" byte
        = . out sig ( bytes_slice der + . sigbits start 1 + . sigbits start . sigbits len )
    } {}

    // Walk TBS children.
    : ~ DerTlv c ( _der_child der tbs )
    ? & == . c ok 1 == . c tag 160 { = c ( _der_next der c ) } {}  // skip [0] version
    = c ( _der_next der c )  // skip serialNumber
    = c ( _der_next der c )  // skip signature alg
    ? != . c ok 1 { ^ out } {}
    = . out issuer ( __der_elem_bytes der c )
    = c ( _der_next der c )  // validity
    ? != . c ok 1 { ^ out } {}
    : DerTlv nb ( _der_child der c )
    : DerTlv na ( _der_next der nb )
    ? | != . nb ok 1 != . na ok 1 { ^ out } {}
    = . out not_before ( __x509_time der nb )
    = . out not_after ( __x509_time der na )
    = c ( _der_next der c )
    ? != . c ok 1 { ^ out } {}
    = . out subject ( __der_elem_bytes der c )
    = c ( _der_next der c )  // subjectPublicKeyInfo
    ? != . c ok 1 { ^ out } {}

    : DerTlv keyalg ( _der_child der c )
    : DerTlv keyoid ( _der_child der keyalg )
    : DerTlv keybits ( _der_next der keyalg )
    ? ( _der_oid_is der keyoid `2a864886f70d010101` ) {
        // RSA: BIT STRING content (after unused-bits byte) is SEQ{n,e}
        = . out key_alg 1
        : DerTlv rsaseq ( der_at der + . keybits start 1 )
        : DerTlv ni ( _der_child der rsaseq )
        : DerTlv ei ( _der_next der ni )
        = . out rsa_n ( _der_uint der ni )
        = . out rsa_e ( _der_uint der ei )
    } {
        ? ( _der_oid_is der keyoid `2a8648ce3d0201` ) {
            // EC: namedCurve param + uncompressed point in the BIT STRING
            = . out key_alg 2
            : DerTlv curve ( _der_next der keyoid )
            : ~ i cc 0
            ? ( _der_oid_is der curve `2a8648ce3d030107` ) { = cc 256 } {}
            ? ( _der_oid_is der curve `2b81040022` ) { = cc 384 } {}
            = . out ec_curve cc
            = . out ec_point ( bytes_slice der + . keybits start 1 + . keybits start . keybits len )
        } {
            ? ( _der_oid_is der keyoid `2b6570` ) {
                = . out key_alg 3
                = . out ec_point ( bytes_slice der + . keybits start 1 + . keybits start . keybits len )
            } {
                // ML-DSA: the BIT STRING holds the encoded public key
                // whole, with no AlgorithmIdentifier parameters — the
                // OID alone fixes the parameter set.
                : ~ i ml 0
                ? ( _der_oid_is der keyoid `608648016503040311` ) { = ml 44 } {}
                ? ( _der_oid_is der keyoid `608648016503040312` ) { = ml 65 } {}
                ? ( _der_oid_is der keyoid `608648016503040313` ) { = ml 87 } {}
                ? > ml 0 {
                    = . out key_alg 4
                    = . out ec_curve ml
                    = . out ec_point ( bytes_slice der + . keybits start 1 + . keybits start . keybits len )
                } {}
            }
        }
    }

    // optional extensions [3]
    = c ( _der_next der c )
    ? & == . c ok 1 == . c tag 163 {
        : ExtInfo ei ( __x509_extensions der c out )
        = . out is_ca . ei is_ca
        = . out path_len . ei path_len
        = . out has_ku . ei has_ku
        = . out ku_cert_sign . ei ku_cert_sign
        = . out has_eku . ei has_eku
        = . out eku_server . ei eku_server
    } {}

    = . out ok T
    ^ out
}

// ── Distinguished names ───────────────────────────────────────────────
// Whether two names (the `subject` and `issuer` of an X509: a whole DER
// Name) are the same name by RFC 5280 §7.1: as many RDNs, in the same
// order, each with the same attributes in any order. An attribute's type is
// compared as an OID, its value as text: whichever string type it is written
// in, white space at its ends left out and every run of it one space, ASCII
// letters without their case. A value of another type is compared as bytes. A
// malformed name is equal to none, itself included.
//
// That is what OpenSSL compares. §7.1 also folds the case of letters outside
// ASCII and normalizes them (NFKC); here, as in OpenSSL, such letters have to
// be the same code points. A chain that breaks that is refused, and the
// tables it takes would make every TLS program a fifth larger.

// One character of a value: the code point, and where the next one begins.
// -1: the value has ended; -2: it is malformed.
: __NameCh { i cp i next }

// Is `tag` a string type whose values are compared as text? UTF8String,
// PrintableString, TeletexString (read as Latin-1), IA5String, VisibleString,
// UniversalString, BMPString.
@ __name_is_text i tag → b {
    ^ | | | | | | == tag 12 == tag 19 == tag 20 == tag 22 == tag 26 == tag 28 == tag 30
}

@ __name_char ( Slice u ) d i tag i pos i end → __NameCh {
    ? >= pos end { ^ @ __NameCh { -1 pos } } {}
    : ~ i cp ( slice_byte d pos )
    : ~ i width 1
    ? & == tag 12 >= cp 128 {
        : Utf8Dec u ( utf8_decode_at d pos )
        ? == . u ok 0 { ^ @ __NameCh { -2 pos } } {}
        = cp . u cp
        = width . u width
    } {}
    ? | == tag 30 == tag 28 {
        = width ? == tag 30 2 4
        ? > + pos width end { ^ @ __NameCh { -2 pos } } {}
        : ~ i k 1
        ~ < k width { = cp | << cp 8 ( slice_byte d + pos k ) = k + k 1 }
        ? | > cp UTF8_MAX & >= cp 55296 <= cp 57343 { ^ @ __NameCh { -2 pos } } {}
    } {}
    ? > + pos width end { ^ @ __NameCh { -2 pos } } {}
    ? & >= cp 65 <= cp 90 { = cp + cp 32 } {}
    ? & >= cp 9 <= cp 13 { = cp 32 } {}
    ^ @ __NameCh { cp + pos width }
}

// The first character at or after `pos` that is no white space.
@ __name_solid ( Slice u ) d i tag i pos i end → __NameCh {
    : ~ __NameCh c ( __name_char d tag pos end )
    ~ == . c cp 32 { = c ( __name_char d tag . c next end ) }
    ^ c
}

// The character after `c`, a run of white space as one space, that at the
// end left out. The run is walked again for what follows it: twice at most.
@ __name_after ( Slice u ) d i tag __NameCh c i end → __NameCh {
    ? == . c cp 32 { ^ ( __name_solid d tag . c next end ) } {}
    : __NameCh n ( __name_char d tag . c next end )
    ? != . n cp 32 { ^ n } {}
    : __NameCh solid ( __name_solid d tag . n next end )
    ^ ? < . solid cp 0 solid n
}

@ __name_text_eq ( Slice u ) da DerTlv a ( Slice u ) db DerTlv b2 → b {
    : i ea + . a start . a len
    : i eb + . b2 start . b2 len
    : ~ __NameCh ca ( __name_solid da . a tag . a start ea )
    : ~ __NameCh cb ( __name_solid db . b2 tag . b2 start eb )
    ~ & == . ca cp . cb cp >= . ca cp 0 {
        = ca ( __name_after da . a tag ca ea )
        = cb ( __name_after db . b2 tag cb eb )
    }
    ^ & == . ca cp -1 == . cb cp -1
}

@ __name_bytes_eq ( Slice u ) da DerTlv a ( Slice u ) db DerTlv b2 → b {
    ? | != . a tag . b2 tag != . a len . b2 len { ^ F } {}
    : ~ i k 0
    ~ < k . a len {
        ? != ( slice_byte da + . a start k ) ( slice_byte db + . b2 start k ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// The element after `t` inside the element that ends at `end`.
@ __name_step ( Vec u ) v DerTlv t i end → DerTlv { ^ ( __der_strict_at v + . t start . t len end ) }

// An AttributeTypeAndValue, SEQUENCE { type OBJECT IDENTIFIER, value ANY }
// and nothing after it. ok = 0 in `value`: it is something else.
: __NameAttr { DerTlv kind DerTlv value }

@ __name_attr ( Vec u ) v DerTlv attr → __NameAttr {
    : i end + . attr start . attr len
    : DerTlv none @ DerTlv { 0 0 0 0 0 }
    ? | == . attr ok 0 != . attr tag 48 { ^ @ __NameAttr { none none } } {}
    : DerTlv kind ( __der_strict_at v . attr start end )
    ? | | == . kind ok 0 != . kind tag 6 == . kind len 0 { ^ @ __NameAttr { none none } } {}
    : DerTlv value ( __name_step v kind end )
    ? != + . value start . value len end { ^ @ __NameAttr { none none } } {}
    ^ @ __NameAttr { kind value }
}

// Is every attribute of an RDN well-formed, its text too?
@ __name_rdn_ok ( Vec u ) v ( Slice u ) d DerTlv a → b {
    : i end + . a start . a len
    : ~ i p . a start
    ~ < p end {
        : DerTlv t ( __der_strict_at v p end )
        : DerTlv value . ( __name_attr v t ) value
        ? == . value ok 0 { ^ F } {}
        ? & ( __name_is_text . value tag ) ! ( __name_text_eq d value d value ) { ^ F } {}
        = p + . t start . t len
    }
    ^ > . a len 0
}

// Are two RDNs the same set? Of the same bytes, if they are well-formed.
// Else: a set has one attribute of a type (X.501), so each is looked for by
// its type and its value compared once, and the time is linear in the text
// whatever a peer sends. With two of one type, or with more than 16
// attributes, an RDN is the same as no other.
@ __name_rdn_eq ( Vec u ) va DerTlv a ( Vec u ) vb DerTlv b2 → b {
    ? | | | == . a ok 0 == . b2 ok 0 != . a tag 49 != . b2 tag 49 { ^ F } {}
    : ( Slice u ) da ( slice_from_vec [u] va )
    : ( Slice u ) db ( slice_from_vec [u] vb )
    ? ( __name_bytes_eq da a db b2 ) { ^ ( __name_rdn_ok va da a ) } {}
    : i ea + . a start . a len
    : i eb + . b2 start . b2 len
    : ~ i count 0
    : ~ i pa . a start
    ~ < pa ea {
        : DerTlv ta ( __der_strict_at va pa ea )
        : __NameAttr x ( __name_attr va ta )
        ? | == . . x value ok 0 == count 16 { ^ F } {}
        // One of its type among the attributes of the other, none among those
        // before it here.
        : ~ i pb . a start
        ~ < pb pa {
            : DerTlv t ( __der_strict_at va pb pa )
            ? ( __name_bytes_eq da . x kind da . ( __name_attr va t ) kind ) { ^ F } {}
            = pb + . t start . t len
        }
        : ~ b found F
        = pb . b2 start
        ~ & ! found < pb eb {
            : DerTlv t ( __der_strict_at vb pb eb )
            : __NameAttr y ( __name_attr vb t )
            ? == . . y value ok 0 { ^ F } {}
            ? ( __name_bytes_eq da . x kind db . y kind ) {
                : b text & ( __name_is_text . . x value tag ) ( __name_is_text . . y value tag )
                ? ! ? text ( __name_text_eq da . x value db . y value ) ( __name_bytes_eq da . x value db . y value ) { ^ F } {}
                = found T
            } {}
            = pb + . t start . t len
        }
        ? ! found { ^ F } {}
        = count + count 1
        = pa + . ta start . ta len
    }
    // Every attribute of `a` is in `b2`: they are the same set if `b2` has no
    // more of them.
    : ~ i pb . b2 start
    ~ & > count 0 < pb eb {
        : DerTlv t ( __der_strict_at vb pb eb )
        ? == . . ( __name_attr vb t ) value ok 0 { ^ F } {}
        = count - count 1
        = pb + . t start . t len
    }
    ^ & & == count 0 == pb eb > . a len 0
}

@ x509_name_eq ( Vec u ) a ( Vec u ) b2 → b {
    : i ea ( vec_len [u] a )
    : i eb ( vec_len [u] b2 )
    : DerTlv na ( __der_strict_at a 0 ea )
    : DerTlv nb ( __der_strict_at b2 0 eb )
    ? | | | == . na ok 0 == . nb ok 0 != . na tag 48 != . nb tag 48 { ^ F } {}
    ? | != + . na start . na len ea != + . nb start . nb len eb { ^ F } {}
    : ~ i pa . na start
    : ~ i pb . nb start
    ~ & < pa ea < pb eb {
        : DerTlv ra ( __der_strict_at a pa ea )
        : DerTlv rb ( __der_strict_at b2 pb eb )
        ? ! ( __name_rdn_eq a ra b2 rb ) { ^ F } {}
        = pa + . ra start . ra len
        = pb + . rb start . rb len
    }
    ^ & == pa ea == pb eb
}

// Case-insensitive hostname match against the certificate SANs, honoring
// a single leading "*." wildcard label (RFC 6125). An IP-literal host is
// matched ONLY against iPAddress SANs (never against dNSNames — so a
// dNSName "192.0.2.1" cannot spoof a connection made to that IP); a
// DNS-name host is matched only against dNSName SANs.
@ x509_matches_host X509 cert s host → b {
    // IP-literal host → compare against iPAddress SANs only.
    : String iphex ( __ipv4_hex host )
    ? > ( string_len iphex ) 0 {
        : ( Vec String ) ips . cert ip_sans
        : i ni ( vec_len [String] ips )
        : ~ i j 0
        : ~ b ipok F
        ~ & ! ipok < j ni {
            ?? ( vec_get [String] ips j ) {
                T sv → { ? ( __ci_eq ( string_data sv ) ( string_data iphex ) ) { = ipok T } {} }
                F _ → {}
            }
            = j + j 1
        }
        ^ ipok
    } {}
    : ( Vec String ) sans . cert sans
    : i n ( vec_len [String] sans )
    : ~ i i 0
    : ~ b ok F
    ~ & ! ok < i n {
        ?? ( vec_get [String] sans i ) {
            T sv → { ? ( __host_match ( string_data sv ) host ) { = ok T } {} }
            F _ → {}
        }
        = i + i 1
    }
    ^ ok
}

// If `host` is a dotted-quad IPv4 literal, return its 8-char lowercase-hex
// (e.g. "192.0.2.1" → "c0000201"); otherwise return "". Pure ASCII, no libc.
@ __ipv4_hex s host → String {
    : i hl ( nurl_str_len host )
    : ~ i octets 0
    : ~ i cur 0
    : ~ i digits 0
    : ~ b okfmt T
    : String out ( string_new )
    : ~ i k 0
    ~ & okfmt < k hl {
        : i ch ( nurl_str_at host hl k )
        ? & >= ch 48 <= ch 57 {
            = cur + * cur 10 - ch 48
            = digits + digits 1
            ? | > cur 255 > digits 3 { = okfmt F } {}
        } {
            ? == ch 46 {
                ? == digits 0 { = okfmt F } {}
                ( __hex_byte out cur )
                = octets + octets 1
                = cur 0 = digits 0
            } { = okfmt F }
        }
        = k + k 1
    }
    ? | | ! okfmt == digits 0 != octets 3 { ^ ( string_new ) } {}
    ( __hex_byte out cur )
    ^ out
}

@ __hex_byte String out i byte → v {
    ( string_push_char out ( __rand_nibble >> & byte 255 4 ) )
    ( string_push_char out ( __rand_nibble & byte 15 ) )
}

// Match `pattern` (a SAN dNSName, possibly "*.example.com") against host,
// ASCII-case-insensitively. The wildcard matches exactly one left label.
@ __host_match s pattern s host → b {
    : i pl ( nurl_str_len pattern )
    : i hl ( nurl_str_len host )
    ? & > pl 1 == ( nurl_str_at pattern pl 0 ) 42 {
        // Only "*.rest" is a valid wildcard: the '*' must be the entire
        // leftmost label (so partial-label "*foo.com" is rejected) and the
        // remainder must span at least two labels (so "*.com" / a wildcard
        // in the public-suffix position is rejected) — RFC 6125 §6.4.3.
        ? != ( nurl_str_at pattern pl 1 ) 46 { ^ F } {}  // require "*."
        : ~ i dots 0
        : ~ i di 2
        ~ < di pl { ? == ( nurl_str_at pattern pl di ) 46 { = dots + dots 1 } {} = di + di 1 }
        ? < dots 1 { ^ F } {}  // need ≥2 labels after "*."
        // "*.rest" — host must end with ".rest" and have no dot in the
        // matched first label.
        : s rest ( nurl_str_slice pattern 1 - pl 1 )  // ".example.com"
        : i rl - pl 1
        ? <= hl rl { ^ F } {}
        : i off - hl rl
        // the matched prefix host[0..off) must contain no dot
        : ~ i k 0
        ~ < k off { ? == ( nurl_str_at host hl k ) 46 { ^ F } {} = k + k 1 }
        : s tail ( nurl_str_slice host off rl )
        ^ ( __ci_eq tail rest )
    } {}
    ^ ( __ci_eq pattern host )
}

@ __ci_eq s a s b → b {
    : i la ( nurl_str_len a )
    ? != la ( nurl_str_len b ) { ^ F } {}
    : ~ i i 0
    ~ < i la {
        ? != ( __lower ( nurl_str_at a la i ) ) ( __lower ( nurl_str_get b i ) ) { ^ F } {}
        = i + i 1
    }
    ^ T
}

@ __lower i c → i { ^ ? & >= c 65 <= c 90 + c 32 c }

// Its fields go with their owner; this lets go of them early (optional).
@ x509_free sink X509 c → v {}
