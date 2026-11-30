// sqlite_pooled.nu — sqlite_open_pooled keeps a file's connections for the
// next open (AGORA-1093): a dropped handle's connection goes back to the
// pool when nothing of its user is left on it, and is closed otherwise.
//
// A TEMP table lives on its connection only, so whether an open sees one
// tells which connection it got: the one the last handle had (reused) or
// a new one.

$ `stdlib/core/string.nu`
$ `stdlib/ext/sqlite.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/std/fs.nu`

// `name` under the platform's temp directory (env_temp_dir).
@ tmp_path s name → String {
    : String p ( env_temp_dir )
    ( string_push_char p 47 )
    ( string_push_str p name )
    ^ p
}

@ show s label b v → v {
    ( nurl_print label ) ( nurl_print `: ` ) ( nurl_print ? v `yes` `no` ) ( nurl_print `\n` )
}

// How many TEMP tables `x` the connection an open of `path` gets holds:
// 1 the one a last handle made (that connection again), 0 none (another
// connection); -1 the open failed, -2 the query did.
@ temp_x s path → i {
    ?? ( sqlite_open_pooled path ) {
        F _ → { ^ -1 }
        T db → {
            ?? ( sqlite_prepare db `SELECT count(*) FROM sqlite_temp_master WHERE name = 'x'` ) {
                F _ → { ^ -2 }
                T q → {
                    ?? ( sqlite_step q ) {
                        T has → { ? has { ^ ( sqlite_column_int q 0 ) } { ^ -2 } }
                        F _ → { ^ -2 }
                    }
                }
            }
        }
    }
}

@ show_i s label i v → v {
    ( nurl_print label ) ( nurl_print `: ` ) ( nurl_print ( nurl_str_int v ) ) ( nurl_print `\n` )
}

// A TEMP table `x` on a pooled connection to `path`; then `tail` (e.g. a
// BEGIN left open) before the handle goes.
@ make_temp s path s tail → b {
    ?? ( sqlite_open_pooled path ) {
        T db → {
            ?? ( sqlite_exec db `CREATE TEMP TABLE x (a)` ) { T _ → {} F _ → { ^ F } }
            ? > ( nurl_str_len tail ) 0 { ?? ( sqlite_exec db tail ) { T _ → {} F _ → { ^ F } } } {}
            ^ T
        }
        F e → {
            ( nurl_print `open: ` ) ( nurl_print ( sqlite_err_name e ) ) ( nurl_print `\n` )
            ^ F
        }
    }
}

// The database file at `path`, made with an ordinary connection.
@ make_file s path → v {
    ?? ( sqlite_open path ) { T db → { : !i SqliteErr _c ( sqlite_exec db `CREATE TABLE IF NOT EXISTS f (a)` ) } F _ → {} }
}

@ main → i {
    : String p ( tmp_path `nurl_sqlite_pooled_test.db` )
    : !v IoErr _r0 ( file_delete ( string_data p ) )
    ( sqlite_pool_close_all )

    // A file the open itself makes is not pooled: its identity before the
    // open cannot be checked.
    ( show `made, on a file the open made` ( make_temp ( string_data p ) `` ) )
    ( show_i `that connection was not pooled (0)` ( temp_x ( string_data p ) ) )
    ( sqlite_pool_close_all )

    ( show `made` ( make_temp ( string_data p ) `` ) )
    ( show_i `the next open gets the same connection (1)` ( temp_x ( string_data p ) ) )

    ( sqlite_pool_close_all )
    ( show_i `after close_all a new one (0)` ( temp_x ( string_data p ) ) )

    ( sqlite_pool_close_all )
    ( show `made, a transaction left open` ( make_temp ( string_data p ) `BEGIN` ) )
    ( show_i `that connection was closed, not pooled (0)` ( temp_x ( string_data p ) ) )

    // A file renamed over the path is another file under the same name: an
    // open gets a connection to it, not the pooled one to the old file.
    ( sqlite_pool_close_all )
    ( show `made on the first file` ( make_temp ( string_data p ) `` ) )
    : String q ( tmp_path `nurl_sqlite_pooled_other.db` )
    : !v IoErr _dq ( file_delete ( string_data q ) )
    ?? ( sqlite_open ( string_data q ) ) { T dbq → { : !i SqliteErr _cq ( sqlite_exec dbq `CREATE TABLE y (b)` ) } F _ → {} }
    // (Windows refuses to rename over a file a connection holds open: that
    // is said as such, never read as a connection's answer.)
    ?? ( fs_rename ( string_data q ) ( string_data p ) ) {
        T _ → { ( show_i `a file renamed over the path: a new connection (0)` ( temp_x ( string_data p ) ) ) }
        F _ → { ( nurl_print `a file renamed over the path: the rename was refused\n` ) }
    }

    ( show `:memory: made` ( make_temp `:memory:` `` ) )
    ( show_i `:memory: is never pooled (0)` ( temp_x `:memory:` ) )

    // A relative name is kept under the file it means when opened: after a
    // chdir, the same name is another file and gets another connection.
    ( sqlite_pool_close_all )
    ?? ( env_cwd ) {
        T home → {
            : !v IoErr _c1 ( env_chdir ( string_data ( env_temp_dir ) ) )
            ( make_file `nurl_sqlite_pooled_rel.db` )
            ( show `relative made` ( make_temp `nurl_sqlite_pooled_rel.db` `` ) )
            ( show_i `the same name, the same directory: reused (1)` ( temp_x `nurl_sqlite_pooled_rel.db` ) )
            : String sub ( tmp_path `nurl_sqlite_pooled_dir` )
            : !v IoErr _m ( dir_create ( string_data sub ) )
            : !v IoErr _c2 ( env_chdir ( string_data sub ) )
            ( make_file `nurl_sqlite_pooled_rel.db` )
            ( show_i `the same name after a chdir: another file (0)` ( temp_x `nurl_sqlite_pooled_rel.db` ) )
            ( sqlite_pool_close_all )
            : !v IoErr _d1 ( file_delete `nurl_sqlite_pooled_rel.db` )
            : !v IoErr _c3 ( env_chdir ( string_data home ) )
            : !v IoErr _d2 ( file_delete ( string_data ( tmp_path `nurl_sqlite_pooled_rel.db` ) ) )
            : !v IoErr _d3 ( dir_remove ( string_data sub ) )
        }
        F _ → {}
    }

    ( sqlite_pool_close_all )
    : !v IoErr _r1 ( file_delete ( string_data p ) )
    ^ 0
}
