// packages/nproxy/src/main.nu — the `nproxy` command.
//
//   nproxy [-c FILE] [-t] [-w N] [--drain-ms MS]
//     -c, --config FILE   the configuration (default nproxy.toml)
//     -t, --test          read the configuration, report, and exit
//     -w, --workers N     worker threads (default: one per core)
//     --drain-ms MS       how long a stop waits for requests under way
//     -V, --version
//   nproxy --gen-cert NAME
//     writes a self-signed pair for NAME into the current directory:
//     NAME.pem/NAME.key (ECDSA P-256) and NAME-mldsa.pem/NAME-mldsa.key
//     (ML-DSA-65) — the tls_cert/tls_key and tls_pq_cert/tls_pq_key of a
//     server block, for development and tests

$ `stdlib/core/string.nu`
$ `stdlib/std/args.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/x509_gen.nu`
$ `config.nu`
$ `serve.nu`

@ nproxy_version → s { ^ `0.1.0` }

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

@ main → i {
    : ArgParser p ( args_new `nproxy` `a post-quantum web server and reverse proxy` )
    ( args_opt p `config` 99 `FILE` `the configuration file (default nproxy.toml)` )
    ( args_flag p `test` 116 `check the configuration and exit` )
    ( args_opt p `workers` 119 `N` `worker threads (default: one per core)` )
    ( args_opt p `drain-ms` 0 `MS` `how long a stop waits for requests under way (default 10000)` )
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
    : String path ( args_value_or p `config` `nproxy.toml` )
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
        ( nurl_print `nproxy: ` )
        ( nurl_print ( string_data path ) )
        ( nurl_println `: configuration is valid` )
        ^ 0
    } {}
    : i workers ( nurl_str_to_int ( string_data ( args_value_or p `workers` `0` ) ) )
    : i drain ( nurl_str_to_int ( string_data ( args_value_or p `drain-ms` `10000` ) ) )
    ?? ( sv_run cfg workers drain ) {
        T _ → { ^ 0 }
        F m → {
            ( nurl_eprint `nproxy: ` )
            ( nurl_eprintln ( string_data m ) )
            ^ 1
        }
    }
}
