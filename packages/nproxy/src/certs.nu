// packages/nproxy/src/certs.nu — the certificates, loaded and kept fresh.
//
// Every TLS server names a certificate pair (tls_cert / tls_key, and an
// optional ML-DSA twin tls_pq_cert / tls_pq_key). A pair named by
// several servers is loaded once. Each TLS address serves its servers'
// pairs as one std/tls_server.nu TlsSites: a client is shown the pair of
// the server whose server_name matches the name it asks for (SNI), and
// the address's first server's otherwise — or, with strict_sni, nothing.
//
// Renewal: `certs_refresh` looks at the files (modification time, size,
// inode) and loads again each pair whose files changed — every second,
// from the housekeeping fiber, and at once on SIGHUP. A pair that loads
// (and whose key is its certificate's) is served from the next
// connection on; a handshake under way keeps the one it began with, so
// nothing is dropped. A pair that does not load is reported and the old
// one stays until the files change again — reported after a second look
// a second later, so a renewal caught between writing its key and its
// certificate is not taken for a broken one.
//
// A tls_acme server's pair (acme.nu) not issued yet — its files missing,
// or left unloadable by a write the process did not live to finish — is a
// self-signed certificate for its first name, made at start; the issued
// one replaces it as any renewal does (autocert.nu issues a pair that does
// not load again).

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/tls_server.nu`
$ `stdlib/std/x509_gen.nu`
$ `config.nu`

// One pair as configured, the files' state when it was last read
// (`stamp`), and what was loaded from them.
: CertPair {
    String cert
    String key
    String pq_cert
    String pq_key
    i stamp
    TlsCertSet set
    i tried  // the files' state when they last failed to load, once, unreported
}

: Certs {
    ( Vec CertPair ) pairs
    ( Vec i ) server_pair  // per server of the configuration: its pair, -1 for a plain one
}

// The files' state, in one number: each file's modification time, size
// and inode (a renewal by symlink swap, as Kubernetes mounts a secret,
// changes the inode), mixed. 0: a file cannot be read.
@ __ct_stamp String cert String key String pq_cert String pq_key → i {
    : ~ i h ( __ct_mix -3750763034362895579 cert )
    = h ? == h 0 0 ( __ct_mix h key )
    = h ? | == h 0 == ( string_len pq_cert ) 0 h ( __ct_mix h pq_cert )
    = h ? | == h 0 == ( string_len pq_key ) 0 h ( __ct_mix h pq_key )
    ^ h
}

// `h` with file `f`'s state mixed in (FNV-1a over the words); 0 when it
// cannot be read.
@ __ct_mix i h0 String f → i {
    ?? ( fs_stat ( string_data f ) ) {
        T st → {
            : ~ i h h0
            = h * ^^ h . st mtime 1099511628211
            = h * ^^ h . st mtime_ns 1099511628211
            = h * ^^ h . st size 1099511628211
            = h * ^^ h . st ino 1099511628211
            ^ ? == h 0 1 h
        }
        F _ → { ^ 0 }
    }
}

// "cannot load the certificate a.pem / a.key: NetTlsKeyLoad …"
@ __ct_load_err String cert String key String pq_cert String pq_key NetErr e → String {
    : String m ( string_from `cannot load the certificate ` )
    ( string_append m cert )
    ( string_push_str m ` / ` )
    ( string_append m key )
    ? > ( string_len pq_cert ) 0 {
        ( string_push_str m ` (ML-DSA ` )
        ( string_append m pq_cert )
        ( string_push_str m ` / ` )
        ( string_append m pq_key )
        ( string_push_str m `)` )
    } {}
    ( string_push_str m `: ` )
    ( string_push_str m ( net_err_name e ) )
    ( string_push_str m ? == 0 ( nurl_str_eq ( net_err_name e ) `NetTlsKeyLoad` ) `` ` (not a key, or not the certificate's)` )
    ^ m
}

// Until a tls_acme server's first certificate is issued: a self-signed
// one for `name`.
@ __ct_placeholder String name → !TlsCertSet NetErr {
    : X509SelfSigned ss ( x509_selfsigned_p256 ( string_data name ) 7 )
    ?? ( tls_ident_pem . ss cert_pem . ss key_pem ) {
        T id → { ^ @ !TlsCertSet NetErr { T ( tls_cert_set id @ ?( Arc TlsIdent ) { F } ) } }
        F e → { ^ @ !TlsCertSet NetErr { F e } }
    }
}

// The state of a certificate and key on disk, in one number (as a pair's
// stamp): it changes when either file does; 0: one cannot be read.
@ certs_stamp String cert String key → i {
    ^ ( __ct_stamp cert key ( string_new ) ( string_new ) )
}

@ __ct_load String cert String key String pq_cert String pq_key → !TlsCertSet NetErr {
    ^ ( tls_cert_set_load ( string_data cert ) ( string_data key ) ( string_data pq_cert ) ( string_data pq_key ) )
}

// The pair of server `v`, loaded unless another server named it already.
@ __ct_pair_of ( Vec CertPair ) pairs VServer v → !i String {
    : i n ( vec_len [CertPair] pairs )
    : ~ i k 0
    ~ < k n {
        : CertPair q ( vec_at [CertPair] pairs k )
        ? & & & ( string_eq . q cert . v tls_cert ) ( string_eq . q key . v tls_key ) ( string_eq . q pq_cert . v tls_pq_cert ) ( string_eq . q pq_key . v tls_pq_key ) {
            ^ @ !i String { T k }
        } {}
        = k + k 1
    }
    : i stamp ( __ct_stamp . v tls_cert . v tls_key . v tls_pq_cert . v tls_pq_key )
    : !TlsCertSet NetErr r ( __ct_load . v tls_cert . v tls_key . v tls_pq_cert . v tls_pq_key )
    // (an ACME pair not issued yet, or not loading: the placeholder — the
    // issued files, when they come, are a change)
    : !TlsCertSet NetErr got ?? r {
        T set → @ !TlsCertSet NetErr { T set }
        F e → {
            // (the stand-in is for the pair ACME keeps: post-quantum files
            // beside it that do not load are the configuration's to fix)
            : b own ?? ( __ct_load . v tls_cert . v tls_key ( string_new ) ( string_new ) ) { T _ → F F _ → T }
            ? ! & . v acme own { ^ @ !i String { F ( __ct_load_err . v tls_cert . v tls_key . v tls_pq_cert . v tls_pq_key e ) } } {}
            ? != stamp 0 {
                ( nurl_eprint `nproxy: acme: ` )
                ( nurl_eprint ( string_data ( __ct_load_err . v tls_cert . v tls_key . v tls_pq_cert . v tls_pq_key e ) ) )
                ( nurl_eprintln `; a self-signed stand-in until it is issued again` )
            } {}
            ( __ct_placeholder ( vec_at [String] . v names 0 ) )
        }
    }
    ?? got {
        T set → {
            ( vec_push [CertPair] pairs @ CertPair { ( string_clone . v tls_cert ) ( string_clone . v tls_key ) ( string_clone . v tls_pq_cert ) ( string_clone . v tls_pq_key ) stamp set 0 } )
            ^ @ !i String { T n }
        }
        F e → { ^ @ !i String { F ( __ct_load_err . v tls_cert . v tls_key . v tls_pq_cert . v tls_pq_key e ) } }
    }
}

// Load every TLS server's pair, and check every TLS server's names are
// ones a client can ask for. Err: what does not load, or which name.
@ certs_load Config cfg → !Certs String {
    : ( Vec CertPair ) pairs ( vec_new [CertPair] )
    : ( Vec i ) sp ( vec_new [i] )
    : i ns ( vec_len [VServer] . cfg servers )
    : ~ i k 0
    ~ < k ns {
        : VServer v ( vec_at [VServer] . cfg servers k )
        ? > ( string_len . v tls_cert ) 0 {
            : i nn ( vec_len [String] . v names )
            : ~ i j 0
            ~ < j nn {
                : String nm ( vec_at [String] . v names j )
                ? ! ( tls_site_name_ok ( string_data nm ) ) {
                    : String m ( string_from `server_name is not a host name a TLS client can ask for: ` )
                    ( string_append m nm )
                    ^ @ !Certs String { F m }
                } {}
                = j + j 1
            }
            ?? ( __ct_pair_of pairs v ) {
                T pi → { ( vec_push [i] sp pi ) }
                F m → { ^ @ !Certs String { F m } }
            }
        } { ( vec_push [i] sp -1 ) }
        = k + k 1
    }
    ^ @ !Certs String { T @ Certs { pairs sp } }
}

// The sites TLS address `li` serves: a set per pair its servers name
// (the first server's is the default), each server's names mapped to its
// pair's set. A name two servers of the address claim goes to the first,
// as a request's Host does (ctx.nu sv_pick_server).
@ certs_sites Certs c Config cfg i li → ( Arc TlsSites ) {
    : Listen l ( vec_at [Listen] . cfg listens li )
    : i ns ( vec_len [i] . l servers )
    : i np ( vec_len [CertPair] . c pairs )
    // pair → its set in these sites, -1 not yet
    : ( Vec i ) set_of ( vec_new [i] )
    : ~ i k 0
    ~ < k np { ( vec_push [i] set_of -1 ) = k + k 1 }
    : i p0 ( vec_at [i] . c server_pair ( vec_at [i] . l servers 0 ) )
    : CertPair d ( vec_at [CertPair] . c pairs p0 )
    : TlsSites s ( tls_sites_new ( tls_cert_set . . d set id . . d set pq ) . cfg strict_sni )
    ( vec_put [i] set_of p0 0 )
    = k 0
    ~ < k ns {
        : i si ( vec_at [i] . l servers k )
        : i pi ( vec_at [i] . c server_pair si )
        ? >= pi 0 {
            : ~ i set ( vec_at [i] set_of pi )
            ? < set 0 {
                : CertPair q ( vec_at [CertPair] . c pairs pi )
                = set ( tls_sites_add s ( tls_cert_set . . q set id . . q set pq ) )
                ( vec_put [i] set_of pi set )
            } {}
            : VServer v ( vec_at [VServer] . cfg servers si )
            : i nn ( vec_len [String] . v names )
            : ~ i j 0
            ~ < j nn {
                : b _first ( tls_sites_name s set ( string_data ( vec_at [String] . v names j ) ) )
                = j + j 1
            }
        } {}
        = k + k 1
    }
    ^ ( arc_new [TlsSites] s )
}

// Load again each pair whose files changed since they were read — every
// pair when `force` (SIGHUP). How many now serve something new; what
// failed is said on stderr, and the old pair stays.
@ certs_refresh Certs c b force → i {
    : i np ( vec_len [CertPair] . c pairs )
    : ~ i changed 0
    : ~ i k 0
    ~ < k np {
        : CertPair p ( vec_at [CertPair] . c pairs k )
        : i st ( __ct_stamp . p cert . p key . p pq_cert . p pq_key )
        // (0: a file is missing just now — a renewal between its writes;
        // the next look sees it. SIGHUP tries anyway, and says why not.)
        ? | force & != st 0 != st . p stamp {
            ?? ( __ct_load . p cert . p key . p pq_cert . p pq_key ) {
                T set → {
                    ( nurl_eprint `nproxy: certificate reloaded: ` )
                    ( nurl_eprintln ( string_data . p cert ) )
                    ( vec_put [CertPair] . c pairs k @ CertPair { ( string_clone . p cert ) ( string_clone . p key ) ( string_clone . p pq_cert ) ( string_clone . p pq_key ) st set 0 } )
                    = changed + changed 1
                }
                F e → {
                    : TlsCertSet keep ( tls_cert_set . . p set id . . p set pq )
                    // the first failure of these files: looked at again
                    // next time, unreported (a renewal between its writes)
                    : b again & ! force != st . p tried
                    ? ! again {
                        : String m ( __ct_load_err . p cert . p key . p pq_cert . p pq_key e )
                        ( nurl_eprint `nproxy: ` )
                        ( nurl_eprint ( string_data m ) )
                        ( nurl_eprintln `; the one loaded before stays` )
                    } {}
                    // (reported: not again until the files change again)
                    ( vec_put [CertPair] . c pairs k @ CertPair { ( string_clone . p cert ) ( string_clone . p key ) ( string_clone . p pq_cert ) ( string_clone . p pq_key ) ? again . p stamp st keep st } )
                }
            }
        } {}
        = k + k 1
    }
    ^ changed
}
