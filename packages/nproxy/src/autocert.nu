// packages/nproxy/src/autocert.nu — certificates from an ACME CA
// (RFC 8555, stdlib/ext/acme.nu), issued and renewed while serving.
//
// One fiber (`au_run`, started by serve.nu when a server has tls_acme)
// keeps every tls_acme server's pair in [acme] state: the account key
// (account.pem, made on first start — never a name a pair's files can
// have, which end in .crt and .key), then for each server
// <first name>.crt and .key. A pair is issued when its files are missing,
// do not load (a key that is not the certificate's: a write the process
// did not live to finish), or no longer name every server_name, and
// renewed in the CA's renewal window (RFC 9773) or two thirds into its
// life. The files are written key first, each by an atomic rename, and
// certs.nu serves them from the next connection on, as any renewal on
// disk.
//
// The CA proves each name over http-01: it fetches
// http://<name>/.well-known/acme-challenge/<token>, and `au_answer`
// answers it on every plain address, before any location, while an
// order waits for it.
//
// A failure (the CA unreachable, a name it could not reach) is reported
// and tried again after a minute, then after twice as long each time, up
// to an hour, for that server alone; what is served meanwhile stays.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/pkey.nu`
$ `stdlib/std/x509.nu`
$ `stdlib/std/x509_gen.nu`
$ `stdlib/std/net.nu`
$ `stdlib/ext/http.nu`
$ `stdlib/ext/acme.nu`
$ `config.nu`
$ `ctx.nu`
$ `certs.nu`

// ── the http-01 answers ─────────────────────────────────────────────

// The answer to a request for `path` (normalised), when it asks for a
// token an order is waiting on: its key authorization ("token.thumbprint").
@ au_answer ( Locked ( Vec String ) ) answers ( Vec u ) path → ?String {
    : ( Slice u ) pre ( slice_of_str `/.well-known/acme-challenge/` )
    : i pl ( slice_len [u] pre )
    : i n ( vec_len [u] path )
    ? <= n pl { ^ @ ?String { F } } {}
    : ~ i k 0
    ~ < k pl {
        ? != # i ( vec_at [u] path k ) ( slice_byte pre k ) { ^ @ ?String { F } } {}
        = k + k 1
    }
    : ( Vec u ) token ( bytes_slice path pl n )
    ^ ( locked_apply [( Vec String ) ? String] answers \ inout ( Vec String ) v → ?String {
        : i m ( vec_len [String] v )
        : ~ i j 0
        ~ < j m {
            : String e ( vec_at [String] v j )
            ? ( __au_is_answer e token ) { ^ @ ?String { T ( string_clone e ) } } {}
            = j + j 1
        }
        ^ @ ?String { F }
    } )
}

// `e` ("token.thumbprint") answers `token`.
@ __au_is_answer String e ( Vec u ) token → b {
    : ( Slice u ) b ( string_bytes e )
    : i tl ( vec_len [u] token )
    ? <= ( slice_len [u] b ) tl { ^ F } {}
    ? != ( slice_byte b tl ) 46 { ^ F } {}
    : ~ i k 0
    ~ < k tl {
        ? != ( slice_byte b k ) # i ( vec_at [u] token k ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// ── files ───────────────────────────────────────────────────────────

@ __au_say s what String detail → v {
    ( nurl_eprint `nproxy: acme: ` )
    ( nurl_eprint what )
    ( nurl_eprintln ( string_data detail ) )
}

@ __au_path String state s file → String {
    : String p ( string_clone state )
    ? ! ( string_ends_with p `/` ) { ( string_push_str p `/` ) } {}
    ( string_push_str p file )
    ^ p
}

// The account's key: account.pem in the state directory, made (and
// written, owner-only) the first time — only when there is no such file:
// one that cannot be read is reported, never replaced (it is the account).
// Err: why it can be neither.
@ __au_account_key String state → !( Vec u ) String {
    : String path ( __au_path state `account.pem` )
    ?? ( read_file ( string_data path ) ) {
        T pem → {
            ?? ( ec_p256_priv_from_pem ( string_data pem ) ) {
                T k → { ^ @ !( Vec u ) String { T k } }
                F _ → {
                    : String m ( string_from `not a P-256 key: ` )
                    ( string_append m path )
                    ^ @ !( Vec u ) String { F m }
                }
            }
        }
        F e → {
            ? ! ( __au_absent e ) {
                : String m ( string_from `cannot read ` )
                ( string_append m path )
                ( string_push_str m `: ` )
                ( string_push_str m ( io_err_msg e ) )
                ^ @ !( Vec u ) String { F m }
            } {}
        }
    }
    ?? ( dir_create_all ( string_data state ) ) {
        T _ → {}
        F e → {
            : String m ( string_from `cannot make the state directory ` )
            ( string_append m state )
            ( string_push_str m `: ` )
            ( string_push_str m ( io_err_msg e ) )
            ^ @ !( Vec u ) String { F m }
        }
    }
    : ( Vec u ) k ( ec_p256_key_new )
    : String pem ( ec_p256_key_pem k )
    ?? ( write_file_private ( string_data path ) ( string_data pem ) ) {
        T _ → { ^ @ !( Vec u ) String { T k } }
        F e → {
            : String m ( string_from `cannot write ` )
            ( string_append m path )
            ( string_push_str m `: ` )
            ( string_push_str m ( io_err_msg e ) )
            ^ @ !( Vec u ) String { F m }
        }
    }
}

@ __au_absent IoErr e → b {
    ^ ?? e {
        NotFound → T
        PermissionDenied → F
        AlreadyExists → F
        Interrupted → F
        UnexpectedEof → F
        WriteFailed → F
        ReadFailed → F
        Other → F
    }
}

// The certificate `pem` loads with the key at `key_path` (its own key).
@ __au_pair_ok String pem String key_path → b {
    ?? ( read_file ( string_data key_path ) ) {
        T kp → { ?? ( tls_ident_pem pem kp ) { T _ → { ^ T } F _ → { ^ F } } }
        F _ → { ^ F }
    }
}

// The certificate on disk names every one of `names` (a renewal for a
// changed server_name is an issuance).
@ __au_names_ok s pem ( Vec String ) names → b {
    : ( Vec u ) der ?? ( pem_to_der pem ) { T d → d F _ → { ^ F } }
    : X509 leaf ( x509_parse der )
    ? ! . leaf ok { ^ F } {}
    : i n ( vec_len [String] names )
    : i ns ( vec_len [String] . leaf sans )
    : ~ i k 0
    ~ < k n {
        : ~ b found F
        : ~ i j 0
        ~ & ! found < j ns {
            = found ( string_eq ( string_to_lower ( vec_at [String] . leaf sans j ) ) ( vec_at [String] names k ) )
            = j + j 1
        }
        ? ! found { ^ F } {}
        = k + k 1
    }
    ^ T
}

// ── issuing ─────────────────────────────────────────────────────────

// Issue server `v`'s certificate (replacing `replaces`, a certID, or "")
// and write its pair — unless the pair on disk changed since the look
// began (`st`, its stamp then): one put there meanwhile (by hand, say) is
// kept, and looked at after the backoff like any changed pair.
@ __au_issue inout Acme a ( Locked ( Vec String ) ) answers VServer v s replaces i st → !String String {
    : ( Locked ( Vec String ) ) pub_to ( Locked_share [( Vec String )] answers )
    : ( @ v s s ) publish \ s token s ka → v {
        : String e ( string_from ka )
        ( locked_with [( Vec String )] pub_to \ ( Vec String ) l → v { ( vec_push [String] l ( string_clone e ) ) } )
    }
    : ( Locked ( Vec String ) ) unpub_from ( Locked_share [( Vec String )] answers )
    : ( @ v s ) unpublish \ s token → v {
        : ( Vec u ) t ( slice_to_vec [u] ( slice_of_str token ) )
        ( locked_update [( Vec String )] unpub_from \ inout ( Vec String ) l → v {
            : ( Vec String ) keep ( vec_new [String] )
            : i n ( vec_len [String] l )
            : ~ i k 0
            ~ < k n {
                : String e ( vec_at [String] l k )
                ? ! ( __au_is_answer e t ) { ( vec_push [String] keep ( string_clone e ) ) } {}
                = k + k 1
            }
            = l keep
        } )
    }
    : ( Vec u ) ck ( ec_p256_key_new )
    : String chain ?? ( acme_issue a . v names ck publish unpublish replaces ) { T x → x F m → { ^ @ !String String { F m } } }
    : String kp ( ec_p256_key_pem ck )
    ? != ( certs_stamp . v tls_cert . v tls_key ) st {
        ^ @ !String String { F ( string_from `the pair changed on disk during the order: kept, the issued one dropped` ) }
    } {}
    ?? ( write_file_private ( string_data . v tls_key ) ( string_data kp ) ) {
        T _ → {}
        F e → { ^ @ !String String { F ( __au_werr . v tls_key e ) } }
    }
    ?? ( write_file_private ( string_data . v tls_cert ) ( string_data chain ) ) {
        T _ → {}
        F e → { ^ @ !String String { F ( __au_werr . v tls_cert e ) } }
    }
    ^ @ !String String { T chain }
}

@ __au_werr String path IoErr e → String {
    : String m ( string_from `cannot write ` )
    ( string_append m path )
    ( string_push_str m `: ` )
    ( string_push_str m ( io_err_msg e ) )
    ^ m
}

// When to look at a pair again (unix seconds), and whether this look
// failed.
: AuLook { i at b failed i stamp i calm }

// Server `v`'s pair looked after once: issued or renewed when due. Its
// times count from when the look ends (an order may take minutes).
// `stamp`: the files' state the time is for, taken before they are read,
// so a pair replaced during the look is looked at again; 0 after an
// issuance (our own files, looked at once more to take theirs). `calm`:
// no look before then, changed files or not — ten seconds after an
// issuance, so no wake orders again at once, and the backoff after a
// failure (one that wrote the key but not the certificate changed them).
@ __au_tend inout Acme a ( Locked ( Vec String ) ) answers VServer v i retry → AuLook {
    : i now ( now_seconds )
    : i st ( certs_stamp . v tls_cert . v tls_key )
    : ~ String old ( string_new )
    : ~ i due 0
    ?? ( read_file ( string_data . v tls_cert ) ) {
        T pem → {
            ? ( __au_names_ok ( string_data pem ) . v names ) {
                // (a pair that does not load is due now; it still names
                // the certificate it replaces)
                ? ( __au_pair_ok pem . v tls_key ) { = due ( acme_renewal_at a ( string_data pem ) now ) } {}
                = old pem
            } {}
        }
        F _ → {}
    }
    ? > due now { ^ @ AuLook { due F st 0 } } {}
    : String id ( acme_cert_id ( string_data old ) )
    // (a CA that will not replace the old one: acme_issue orders afresh;
    // any other failure, the files' writes included, waits its backoff)
    : !String String r ( __au_issue a answers v ( string_data id ) st )
    : i done ( now_seconds )
    ?? r {
        T chain → {
            ( __au_say `certificate issued: ` . v tls_cert )
            // looked at again when its renewal is due — not sooner than in
            // ten seconds, whatever the CA's window says
            : i at ( acme_renewal_at a ( string_data chain ) done )
            ^ @ AuLook { ? < at + done 10 + done 10 at F 0 + done 10 }
        }
        F m → {
            : String w ( string_clone . v tls_cert )
            ( string_push_str w `: ` )
            ( string_append w m )
            ( __au_say `no certificate: ` w )
            ^ @ AuLook { + done retry T st + done retry }
        }
    }
}

// ── the fiber ───────────────────────────────────────────────────────

// Wait until `until` (unix seconds) or a stop; F: stopping.
@ __au_wait Rt rt i until → b {
    ~ < ( now_seconds ) until {
        ? != ( atomic_load . . rt drain phase ) 0 { ^ F } {}
        ( sleep_ms 1000 )
    }
    ^ == ( atomic_load . . rt drain phase ) 0
}

// The fiber: the session with the CA (tried again until it is had),
// then every tls_acme pair looked after until the process stops.
@ au_run ( Arc Rt ) ar → v {
    : Rt rt ( arc_get [Rt] ar )
    : HttpOptions opt @ HttpOptions { 30000 10000 0 0 1 `nproxy-acme` }
    : ~ i retry 60
    ~ T {
        ?? ( __au_session . rt cfg opt ) {
            T a → {
                ( __au_tend_all rt a )
                ^
            }
            F m → {
                ( __au_say `` m )
                ? ! ( __au_wait rt + ( now_seconds ) retry ) { ^ } {}
                = retry ? < retry 1800 * retry 2 3600
            }
        }
    }
}

// Every tls_acme pair looked after when its own time comes (`at`, per
// server), a failure tried again after its own backoff (`back`), until the
// process stops. A time holds for the files it was taken from (`seen`):
// a pair changed on disk since (put there by hand, say) is looked at
// anew at the next wake, whose time may be sooner — not before `calm`.
@ __au_tend_all Rt rt sink Acme a0 → v {
    : Config cfg . rt cfg
    // (A value of its own: an order gives its fields new values.)
    : ~ Acme a ( mem_dup a0 )
    : i ns ( vec_len [VServer] . cfg servers )
    : ( Vec i ) at ( vec_new [i] )
    : ( Vec i ) back ( vec_new [i] )
    : ( Vec i ) seen ( vec_new [i] )
    : ( Vec i ) calm ( vec_new [i] )
    : ~ i k 0
    ~ < k ns {
        ( vec_push [i] at 0 )
        ( vec_push [i] back 60 )
        ( vec_push [i] seen 0 )
        ( vec_push [i] calm 0 )
        = k + k 1
    }
    ~ T {
        : ~ i next + ( now_seconds ) 3600
        = k 0
        ~ < k ns {
            : VServer v ( vec_at [VServer] . cfg servers k )
            ? & . v acme ! ( __au_seen cfg k ) {
                : b moved != ( certs_stamp . v tls_cert . v tls_key ) ( vec_at [i] seen k )
                : i t ( now_seconds )
                ? & >= t ( vec_at [i] calm k ) | moved >= t ( vec_at [i] at k ) {
                    : i r ( vec_at [i] back k )
                    : AuLook lk ( __au_tend a . rt acme_answers v r )
                    ( vec_put [i] at k . lk at )
                    ( vec_put [i] back k ? . lk failed ? < r 1800 * r 2 3600 60 )
                    ( vec_put [i] seen k . lk stamp )
                    ( vec_put [i] calm k . lk calm )
                } {}
                = next ? < ( vec_at [i] at k ) next ( vec_at [i] at k ) next
            } {}
            = k + k 1
        }
        ? ! ( __au_wait rt next ) { ^ } {}
    }
}

// An earlier tls_acme server keeps the same files (the same first name).
@ __au_seen Config cfg i si → b {
    : String c . ( vec_at [VServer] . cfg servers si ) tls_cert
    : ~ i k 0
    ~ < k si {
        : VServer v ( vec_at [VServer] . cfg servers k )
        ? & . v acme ( string_eq . v tls_cert c ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

// The CA's directory read, and the account made or found.
@ __au_session Config cfg HttpOptions opt → !Acme String {
    : ( Vec u ) key ?? ( __au_account_key . cfg acme_state ) { T k → k F m → { ^ @ !Acme String { F m } } }
    : ~ Acme a ?? ( acme_new ( string_data . cfg acme_directory ) key opt ) { T x → x F m → { ^ @ !Acme String { F m } } }
    ?? ( acme_account a ( string_data . cfg acme_email ) ) {
        T _ → { ^ @ !Acme String { T a } }
        F m → { ^ @ !Acme String { F m } }
    }
}
