// packages/psql/src/main.nu — the `psql` command: a pure-NURL PostgreSQL
// client. Connects over the v3 wire protocol with optional TLS (pure-NURL,
// no libpq / no OpenSSL needed on the target), authenticates with
// trust / cleartext / MD5 / SCRAM-SHA-256, and behaves like psql for
// everyday use: aligned result tables, backslash meta-commands, a
// multi-line REPL terminated by ';', and one-shot `-c`.
//
//   psql [flags] ["postgres://user:pass@host:port/db?sslmode=..."]
//     -h HOST        host (default $PGHOST or localhost)
//     -p PORT        port (default $PGPORT or 5432)
//     -U USER        user (default $PGUSER or postgres)
//     -d DB          database (default $PGDATABASE or the user)
//     -c SQL         run one command and exit; otherwise read from stdin
//     --sslmode M    disable | prefer | require | verify-full (default
//                    $PGSSLMODE, else prefer — libpq's default)
//   Password is taken from $PGPASSWORD.
//
//   Meta-commands (when no statement is pending):
//     \dt          list tables          \l         list databases
//     \d TABLE     describe a table     \du        list roles
//     \dn          list schemas         \conninfo  connection info
//     \?           this help            \q         quit

$ `stdlib/core/io.nu`
$ `stdlib/std/term.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/env.nu`
$ `deps/cli/src/cli.nu`
$ `pg.nu`
$ `stdlib/core/slice.nu`

// ── result rendering ───────────────────────────────────────────────

// Append `s` then pad with spaces out to `width` (left-aligned).
@ __pad String dst String s i width → v {
    ( string_push_str dst ( string_data s ) )
    : ~ i k ( string_len s )
    ~ < k width { ( string_push_char dst 32 ) = k + k 1 }
}

// Append `width-len` leading spaces then `s` (right-aligned).
@ __pad_r String dst String s i width → v {
    : ~ i k ( string_len s )
    ~ < k width { ( string_push_char dst 32 ) = k + k 1 }
    ( string_push_str dst ( string_data s ) )
}

// True when `txt` looks like a number (optional leading '-', digits, at
// most one '.') — used to right-align numeric columns the way psql does.
@ __is_num s txt → b {
    : ( Slice u ) txt_v ( slice_of_str txt )
    : i n ( nurl_str_len txt )
    ? == n 0 { ^ F } {}
    : ~ i k 0
    : ~ i digits 0
    : ~ i dots 0
    ~ < k n {
        : i ch ( slice_byte txt_v k )
        ? & == k 0 == ch 45 {} {
            ? & >= ch 48 <= ch 57 { = digits + digits 1 } {
                ? == ch 46 { = dots + dots 1 } { ^ F }
            }
        }
        = k + k 1
    }
    ^ & > digits 0 <= dots 1
}

// A column is right-aligned when it has at least one value and every
// non-NULL value is numeric.
@ __col_numeric PgResult r i col i nr → b {
    : ~ i any 0
    : ~ i rr 0
    ~ < rr nr {
        ? ( __is_null r rr col ) {} {
            = any 1
            ? ( __is_num ( string_data ( __text r rr col ) ) ) {} { ^ F }
        }
        = rr + rr 1
    }
    ^ == any 1
}

@ __wat ( Vec u ) v i k → i {
    ?? ( vec_get [u] v k ) { T x → ^ # i x F _ → ^ 0 }
}

@ __is_null PgResult r i row i col → b { ^ ?? ( pg_is_null ( pg_row r row ) col ) { T x → x F _ → T } }

// The cell as text, empty for NULL.
@ __text PgResult r i row i col → String {
    ?? ( pg_get_s ( pg_row r row ) col ) {
        T o → { ?? o { T t → { ^ t } F → {} } }
        F _ → {}
    }
    ^ ( string_new )
}

// Render a PgResult as a psql-style aligned table (or the command tag for
// statements that return no rows).
@ __print_result PgResult r → v {
    : i nc . r ncols
    : i nr . r nrows
    ? == nc 0 {
        ( nurl_print ( string_data ( pg_result_tag r ) ) ) ( nurl_print `\n` )
        ^ v
    } {}

    // Column widths (max of header and cells) and right-justify flags.
    : ( Vec u ) widths ( vec_with_cap [u] nc )
    : ( Vec u ) rjust ( vec_with_cap [u] nc )
    : ~ i c 0
    ~ < c nc {
        : ~ i w ( string_len ( pg_result_col r c ) )
        : ~ i rr 0
        ~ < rr nr {
            ? ( __is_null r rr c ) {} {
                : i cw ( string_len ( __text r rr c ) )
                ? > cw w { = w cw } {}
            }
            = rr + rr 1
        }
        ( vec_push [u] widths # u ? > w 255 255 w )
        ( vec_push [u] rjust # u ? ( __col_numeric r c nr ) 1 0 )
        = c + c 1
    }

    // Header:  ` h0 | h1 | … `
    : String hdr ( string_with_cap 80 )
    = c 0
    ~ < c nc {
        : i w ( __wat widths c )
        ? > c 0 { ( string_push_char hdr 124 ) } {}
        ( string_push_char hdr 32 )
        ? == ( __wat rjust c ) 1 { ( __pad_r hdr ( pg_result_col r c ) w ) } { ( __pad hdr ( pg_result_col r c ) w ) }
        ( string_push_char hdr 32 )
        = c + c 1
    }
    ( nurl_print ( string_data hdr ) ) ( nurl_print `\n` )

    // Separator:  `----+-----+…`
    : String sep ( string_with_cap 80 )
    = c 0
    ~ < c nc {
        : i w ( __wat widths c )
        ? > c 0 { ( string_push_char sep 43 ) } {}
        : ~ i d + w 2
        ~ > d 0 { ( string_push_char sep 45 ) = d - d 1 }
        = c + c 1
    }
    ( nurl_print ( string_data sep ) ) ( nurl_print `\n` )

    // Rows.
    : ~ i rr 0
    ~ < rr nr {
        : String row ( string_with_cap 80 )
        = c 0
        ~ < c nc {
            : i w ( __wat widths c )
            ? > c 0 { ( string_push_char row 124 ) } {}
            ( string_push_char row 32 )
            ? ( __is_null r rr c ) {
                : ~ i k 0
                ~ < k w { ( string_push_char row 32 ) = k + k 1 }
            } {
                ? == ( __wat rjust c ) 1 { ( __pad_r row ( __text r rr c ) w ) } { ( __pad row ( __text r rr c ) w ) }
            }
            ( string_push_char row 32 )
            = c + c 1
        }
        ( nurl_print ( string_data row ) ) ( nurl_print `\n` )
        = rr + rr 1
    }

    : String foot ( string_with_cap 16 )
    ( string_push_str foot `(` )
    ( string_push_int foot nr )
    ( string_push_str foot ? == nr 1 ` row)` ` rows)` )
    ( nurl_print ( string_data foot ) ) ( nurl_print `\n\n` )

}

// Run one statement and render rows / tag / error.
@ __run_one PgSession c s sql → v {
    ?? ( pg_script c sql ) {
        T r → { ( __print_result r ) }
        F e → {
            ( nurl_eprint `ERROR:  ` )
            ( nurl_eprint ( string_data ( pg_err_text e ) ) )
            ( nurl_eprint `\n` )
        }
    }
}

// ── meta-commands ──────────────────────────────────────────────────

// Quote `txt` as a SQL string literal: wrap in single quotes, double any
// embedded single quotes.
@ __quote_lit s txt → String {
    : ( Slice u ) txt_v ( slice_of_str txt )
    : i n ( nurl_str_len txt )
    : String out ( string_with_cap + n 4 )
    ( string_push_char out 39 )
    : ~ i k 0
    ~ < k n {
        : i ch ( slice_byte txt_v k )
        ? == ch 39 { ( string_push_char out 39 ) } {}
        ( string_push_char out ch )
        = k + k 1
    }
    ( string_push_char out 39 )
    ^ out
}

@ __meta_help → v {
    ( nurl_print `Meta-commands:\n` )
    ( nurl_print `  \dt          list tables\n` )
    ( nurl_print `  \d  TABLE    describe a table's columns\n` )
    ( nurl_print `  \dn          list schemas\n` )
    ( nurl_print `  \l           list databases\n` )
    ( nurl_print `  \du          list roles\n` )
    ( nurl_print `  \conninfo    show connection info\n` )
    ( nurl_print `  \?           this help\n` )
    ( nurl_print `  \q           quit\n` )
    ( nurl_print `Anything else is sent to the server as SQL (end with ';').\n` )
}

@ __conninfo PgSession c → v {
    ( nurl_print `You are connected to database "` )
    ( nurl_print ( string_data ( pg_conn_db_name . c conn ) ) )
    ( nurl_print `" as user "` )
    ( nurl_print ( string_data ( pg_conn_user_name . c conn ) ) )
    ( nurl_print `" on host "` )
    ( nurl_print ( string_data ( pg_conn_host_name . c conn ) ) )
    ( nurl_print `"` )
    ? ( pg_conn_tls . c conn ) { ( nurl_print ` (TLS encrypted)` ) } {}
    ( nurl_print `.\n` )
}

@ __describe PgSession c s tbl → v {
    : String lit ( __quote_lit tbl )
    : String q ( string_with_cap 256 )
    ( string_push_str q `SELECT column_name AS column, data_type AS type, is_nullable AS nullable, column_default AS default FROM information_schema.columns WHERE table_name = ` )
    ( string_push_str q ( string_data lit ) )
    ( string_push_str q ` ORDER BY ordinal_position` )
    ( __run_one c ( string_data q ) )
}

// Returns 1 to quit, 0 to continue. `cmd` starts with '\'.
@ __handle_meta PgSession c s cmd → i {
    ? ( nurl_str_eq cmd `\q` ) { ^ 1 } {}
    ? ( nurl_str_eq cmd `\?` ) { ( __meta_help ) ^ 0 } {}
    ? ( nurl_str_eq cmd `\conninfo` ) { ( __conninfo c ) ^ 0 } {}
    ? ( nurl_str_eq cmd `\dt` ) {
        ( __run_one c `SELECT schemaname AS "Schema", tablename AS "Name", tableowner AS "Owner" FROM pg_catalog.pg_tables WHERE schemaname NOT IN ('pg_catalog','information_schema') ORDER BY 1,2` )
        ^ 0
    } {}
    ? ( nurl_str_eq cmd `\l` ) {
        ( __run_one c `SELECT datname AS "Name" FROM pg_database WHERE datistemplate = false ORDER BY 1` )
        ^ 0
    } {}
    ? ( nurl_str_eq cmd `\du` ) {
        ( __run_one c `SELECT rolname AS "Role", rolsuper AS "Superuser", rolcanlogin AS "Login" FROM pg_roles ORDER BY 1` )
        ^ 0
    } {}
    ? ( nurl_str_eq cmd `\dn` ) {
        ( __run_one c `SELECT nspname AS "Name", pg_catalog.pg_get_userbyid(nspowner) AS "Owner" FROM pg_catalog.pg_namespace WHERE nspname NOT LIKE 'pg_%' AND nspname <> 'information_schema' ORDER BY 1` )
        ^ 0
    } {}
    ? ( nurl_str_starts cmd `\d ` ) {
        : String raw ( string_from ( nurl_str_slice cmd 3 - ( nurl_str_len cmd ) 3 ) )
        : String tbl ( string_trim raw )
        ( __describe c ( string_data tbl ) )
        ^ 0
    } {}
    ( nurl_eprint `invalid command: ` ) ( nurl_eprint cmd ) ( nurl_eprint `\nTry \? for help.\n` )
    ^ 0
}

// ── REPL ───────────────────────────────────────────────────────────

// Process one input line. Accumulates into `buf` until a ';' terminator,
// then executes. Meta-commands act only when no statement is pending.
// Returns 1 to quit, 0 to continue.
@ __process_line PgSession c String buf String line → i {
    : String t ( string_trim line )
    : i tl ( string_len t )
    ? == tl 0 { ^ 0 } {}
    ? & == ( string_len buf ) 0 == ( string_get t 0 ) 92 {
        : i q ( __handle_meta c ( string_data t ) )
        ^ q
    } {}
    ( string_push_str buf ( string_data t ) )
    ( string_push_char buf 32 )
    : b done ( string_ends_with t `;` )
    ? done {
        ( __run_one c ( string_data buf ) )
        ( string_clear buf )
    } {}
    ^ 0
}

@ __repl PgSession c i tty → v {
    : ~ String buf ( string_new )
    : ~ b running T
    ~ running {
        ? != tty 0 { ( nurl_print ? == ( string_len buf ) 0 `nurl=> ` `nurl-> ` ) } {}
        : String line ( read_line )
        ? & == ( string_len line ) 0 ( stdin_eof ) {
            = running F
            ? != tty 0 { ( nurl_print `\n` ) } {}
        } {
            : i q ( __process_line c buf line )
            ? != q 0 { = running F } {}
        }
    }
}

@ __banner PgSession c → v {
    ( nurl_print `psql (NURL) — pure-NURL PostgreSQL client\n` )
    ( nurl_print `Connected to "` ) ( nurl_print ( string_data ( pg_conn_db_name . c conn ) ) )
    ( nurl_print `" as "` ) ( nurl_print ( string_data ( pg_conn_user_name . c conn ) ) ) ( nurl_print `"` )
    ? > ( string_len ( pg_conn_server_version . c conn ) ) 0 { ( nurl_print ` (server ` ) ( nurl_print ( string_data ( pg_conn_server_version . c conn ) ) ) ( nurl_print `)` ) } {}
    ? ( pg_conn_tls . c conn ) { ( nurl_print ` [TLS]` ) } {}
    ( nurl_print `\nType \? for help, \q to quit.\n\n` )
}

// ── connecting ─────────────────────────────────────────────────────

// Connect, and if the server demands a password we don't have, prompt for
// one on the terminal (echo disabled) and retry once — the way psql does.
@ __connect PgConfig cfg b tty → !PgSession PgError {
    ?? ( pg_session cfg ) {
        T c → { ^ @ !PgSession PgError { T c } }
        F e → {
            : b need ?? . e kind { PgNeedPassword → tty _ → F }
            ? ! need { ^ @ !PgSession PgError { F e } } {}
            : String prompt ( string_from `Password for user ` )
            ( string_append prompt . cfg user )
            ( string_push_str prompt `: ` )
            : ~ PgConfig again ( pg_config_clone cfg )
            = . again password ( term_read_password ( string_data prompt ) )
            ^ ( pg_session again )
        }
    }
}

// The settings: the flags, and over them the URL when there is one.
@ __settings CliCtx x → !PgConfig PgError {
    : ~ PgConfig cfg ( pg_config_new )
    = . cfg host ( ctx_str x `host` )
    = . cfg port ( ctx_int x `port` )
    = . cfg user ( ctx_str x `user` )
    = . cfg password ( ctx_str x `password` )
    = . cfg database ( ctx_str x `dbname` )
    = . cfg application_name ( string_from `psql` )
    ?? ( pg_sslmode ( string_data ( ctx_str x `sslmode` ) ) ) {
        T m → { = . cfg sslmode m }
        F → { ^ @ !PgConfig PgError { F ( pg_error_text # PgErrKind PgBadConfig `--sslmode is one of disable, prefer, require, verify-ca and verify-full` ) } }
    }
    : String roots ( ctx_str x `sslrootcert` )
    ? > ( string_len roots ) 0 {
        = . cfg roots @ ?TlsRoots { T \ ( pg_roots_file ( string_data roots ) ) }
    } {}
    ? > ( ctx_nargs x ) 1 { ^ @ !PgConfig PgError { F ( pg_error_text # PgErrKind PgBadConfig `one argument at most, a postgres:// URL` ) } } {}
    ? == ( ctx_nargs x ) 1 { ^ ( pg_config_over cfg ( string_data ( ctx_arg x 0 ) ) ) } {}
    ^ @ !PgConfig PgError { T cfg }
}

@ __complain s what PgError e → v {
    ( nurl_eprint `psql: ` )
    ( nurl_eprint what )
    ( nurl_eprint ( string_data ( pg_err_text e ) ) )
    ( nurl_eprint `\n` )
}

// The whole program is one default command (psql style): flags, an optional
// postgres://… URL positional, then one-shot -c or the REPL.
@ __psql_go CliCtx x → i {
    : PgConfig cfg ?? ( __settings x ) {
        T c → c
        F e → { ( __complain `` e ) ^ 2 }
    }
    : String sql ( ctx_str x `command` )
    : b have_c > ( string_len sql ) 0
    : b tty ( term_is_tty 0 )
    ?? ( __connect cfg tty ) {
        F e → {
            ( __complain `connection failed: ` e )
            ?? . e kind {
                PgInsecureAuth → { ( nurl_eprint `psql: the server declined TLS and asked for the password in the clear or as MD5, which anyone in the path could have asked for too; use --sslmode require (or verify-full), or --sslmode disable to send it anyway\n` ) }
                _ → {}
            }
            ^ 1
        }
        T c → {
            ? have_c {
                : String t ( string_trim sql )
                ? & > ( string_len t ) 0 == ( string_get t 0 ) 92 {
                    : i _q ( __handle_meta c ( string_data t ) )
                } {
                    ( __run_one c ( string_data sql ) )
                }
            } {
                ? tty { ( __banner c ) } {}
                ( __repl c ? tty 1 0 )
            }
            ^ 0
        }
    }
}

@ main → i {
    : Cli c ( cli_new `psql` `a pure-NURL PostgreSQL client (no libpq, no OpenSSL); postgres://user:pass@host:port/db?sslmode=… as the argument` ( pkg_version ) )
    ( cli_flag_str c `host` 104 `HOST` `server host` `localhost` `PGHOST` )
    ( cli_flag_int c `port` 112 `PORT` `server port` 5432 `PGPORT` )
    ( cli_flag_str c `user` 85 `USER` `user name` `postgres` `PGUSER` )
    ( cli_flag_str c `password` 0 `PASS` `password (usually via $PGPASSWORD)` `` `PGPASSWORD` )
    ( cli_flag_str c `dbname` 100 `DB` `database (default: the user name)` `` `PGDATABASE` )
    ( cli_flag_str c `command` 99 `SQL` `run one command and exit (otherwise start a REPL)` `` `` )
    ( cli_flag_str c `sslmode` 0 `MODE` `disable | prefer | require | verify-ca | verify-full (the last two check the server's certificate)` `prefer` `PGSSLMODE` )
    ( cli_flag_str c `sslrootcert` 0 `FILE` `the certificates to trust, a PEM file (default: the system's)` `` `PGSSLROOTCERT` )
    ( cli_default c \ CliCtx x → i { ^ ( __psql_go x ) } )
    : i rc ( cli_run c )
    ^ rc
}
