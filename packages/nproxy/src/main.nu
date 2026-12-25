// packages/nproxy/src/main.nu — the `nproxy` command.
//
//   nproxy [-c FILE] [-t] [-w N] [--drain-ms MS]
//     -c, --config FILE   the configuration (default $NPROXY_CONFIG, else
//                         nproxy.toml)
//     -t, --test          read the configuration, report, and exit
//     -w, --workers N     worker threads (default $NPROXY_WORKERS, else
//                         one per core)
//     --drain-ms MS       how long a stop waits for requests under way
//                         (default $NPROXY_DRAIN_MS, else 10000)
//     -V, --version
//   A flag given wins over its variable. The configuration file's own
//   ${NAME} references are filled from the environment (config.nu).
//   nproxy --gen-cert NAME
//     writes a self-signed pair for NAME into the current directory:
//     NAME.pem/NAME.key (ECDSA P-256) and NAME-mldsa.pem/NAME-mldsa.key
//     (ML-DSA-65) — the tls_cert/tls_key and tls_pq_cert/tls_pq_key of a
//     server block, for development and tests

$ `stdlib/core/string.nu`
$ `stdlib/std/args.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/x509_gen.nu`
$ `stdlib/ext/env.nu`
$ `config.nu`
$ `serve.nu`

@ nproxy_version → s { ^ ( pkg_version ) }

// One file, the key ones readable by the owner only.
@ __gen_write String path String body b private → b {
    : !v IoErr r ? private ( write_file_private ( string_data path ) ( string_data body ) ) ( write_file ( string_data path ) ( string_data body ) )
    ?? r {
        T _ → { ( nurl_print `nproxy: wrote ` ) ( nurl_println ( string_data path ) ) ^ T }
        F _ → { ( nurl_eprint `nproxy: cannot write ` ) ( nurl_eprintln ( string_data path ) ) ^ F }
    }
}

@ __gen_cert String name → i {
    : X509SelfSigned ec ( x509_selfsigned_p256 ( string_data name ) 365 )
    : X509SelfSigned pq ( x509_selfsigned_mldsa 65 ( string_data name ) 365 )
    : String a ( string_clone name ) ( string_push_str a `.pem` )
    : String b ( string_clone name ) ( string_push_str b `.key` )
    : String c ( string_clone name ) ( string_push_str c `-mldsa.pem` )
    : String d ( string_clone name ) ( string_push_str d `-mldsa.key` )
    ? ! ( __gen_write a . ec cert_pem F ) { ^ 1 } {}
    ? ! ( __gen_write b . ec key_pem T ) { ^ 1 } {}
    ? ! ( __gen_write c . pq cert_pem F ) { ^ 1 } {}
    ? ! ( __gen_write d . pq key_pem T ) { ^ 1 } {}
    ^ 0
}

// An option's value: the flag's, else the environment variable's, else
// `dflt`. `from`: where it came from, for an error.
@ __opt ArgParser p s name s var s dflt String from → String {
    ? ( args_present p name ) {
        ( string_push_str from `--` )
        ( string_push_str from name )
        ^ ( args_value_or p name dflt )
    } {}
    ?? ( env_get var ) {
        T v → {
            ? > ( string_len v ) 0 {
                ( string_push_str from var )
                ^ v
            } {}
        }
        F → {}
    }
    ( string_push_str from `--` )
    ( string_push_str from name )
    ^ ( string_from dflt )
}

// A whole-number option between `lo` and `hi` (flag, variable or
// default), or -1 after saying why.
@ __num_arg ArgParser p s name s var s dflt i lo i hi → i {
    : String from ( string_new )
    : String text ( __opt p name var dflt from )
    : i v ?? ( string_to_int text ) { T x → x F _ → -1 }
    ? | < v lo > v hi {
        : String m ( string_from `nproxy: ` )
        ( string_append m from )
        ( string_push_str m ` takes a whole number from ` )
        ( string_push_int m lo )
        ( string_push_str m ` to ` )
        ( string_push_int m hi )
        ( string_push_str m `, not ` )
        ( string_append m text )
        ( nurl_eprintln ( string_data m ) )
        ^ -1
    } {}
    ^ v
}

@ main → i {
    : ArgParser p ( args_new `nproxy` `a post-quantum web server and reverse proxy` )
    ( args_opt p `config` 99 `FILE` `the configuration file (default $NPROXY_CONFIG, else nproxy.toml)` )
    ( args_flag p `test` 116 `check the configuration and exit` )
    ( args_opt p `workers` 119 `N` `worker threads (default $NPROXY_WORKERS, else one per core)` )
    ( args_opt p `drain-ms` 0 `MS` `how long a stop waits for requests under way (default $NPROXY_DRAIN_MS, else 10000)` )
    ( args_opt p `gen-cert` 0 `NAME` `write a self-signed ECDSA + ML-DSA pair for NAME and exit` )
    ( args_flag p `version` 86 `print the version` )
    ( args_flag p `help` 104 `this help` )
    ? ! ( args_parse_argv p ) {
        ( nurl_eprint `nproxy: ` )
        ( nurl_eprintln ( args_error p ) )
        ^ 2
    } {}
    ? ( args_present p `help` ) { ( nurl_print ( string_data ( args_usage p ) ) ) ^ 0 } {}
    ? ( args_present p `version` ) { ( nurl_print `nproxy ` ) ( nurl_println ( nproxy_version ) ) ^ 0 } {}
    ? ( args_present p `gen-cert` ) { ^ ( __gen_cert ( args_value_or p `gen-cert` `localhost` ) ) } {}
    : String pfrom ( string_new )
    : String path ( __opt p `config` `NPROXY_CONFIG` `nproxy.toml` pfrom )
    : Config cfg ?? ( config_load ( string_data path ) ) {
        T c → c
        F m → {
            ( nurl_eprint `nproxy: ` )
            ( nurl_eprint ( string_data path ) )
            ( nurl_eprint `: ` )
            ( nurl_eprintln ( string_data m ) )
            ^ 1
        }
    }
    ? ( args_present p `test` ) {
        // the certificates too: each pair loads, and its key is its own
        ?? ( certs_load cfg ) {
            T _ → {}
            F m → {
                ( nurl_eprint `nproxy: ` )
                ( nurl_eprint ( string_data path ) )
                ( nurl_eprint `: ` )
                ( nurl_eprintln ( string_data m ) )
                ^ 1
            }
        }
        ( nurl_print `nproxy: ` )
        ( nurl_print ( string_data path ) )
        ( nurl_println `: configuration is valid` )
        ^ 0
    } {}
    : i workers ( __num_arg p `workers` `NPROXY_WORKERS` `0` 0 4096 )
    ? < workers 0 { ^ 2 } {}
    : i drain ( __num_arg p `drain-ms` `NPROXY_DRAIN_MS` `10000` 0 86400000 )
    ? < drain 0 { ^ 2 } {}
    ?? ( sv_run cfg workers drain ) {
        T _ → { ^ 0 }
        F m → {
            ( nurl_eprint `nproxy: ` )
            ( nurl_eprintln ( string_data m ) )
            ^ 1
        }
    }
}
