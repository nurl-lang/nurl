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

// Does the connection an open of `path` gets hold the TEMP table `x`?
@ sees_temp s path → b {
    ?? ( sqlite_open_pooled path ) {
        T db → { ?? ( sqlite_exec db `SELECT 1 FROM temp.x` ) { T _ → { ^ T } F _ → { ^ F } } }
        F _ → { ^ F }
    }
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

@ main → i {
    : String p ( tmp_path `nurl_sqlite_pooled_test.db` )
    : !v IoErr _r0 ( file_delete ( string_data p ) )
    ( sqlite_pool_close_all )

    ( show `made` ( make_temp ( string_data p ) `` ) )
    ( show `the next open gets the same connection` ( sees_temp ( string_data p ) ) )

    ( sqlite_pool_close_all )
    ( show `after close_all a new one` ! ( sees_temp ( string_data p ) ) )

    ( sqlite_pool_close_all )
    ( show `made, a transaction left open` ( make_temp ( string_data p ) `BEGIN` ) )
    ( show `that connection was closed, not pooled` ! ( sees_temp ( string_data p ) ) )

    ( show `:memory: made` ( make_temp `:memory:` `` ) )
    ( show `:memory: is never pooled` ! ( sees_temp `:memory:` ) )

    // A relative name is kept under the file it means when opened: after a
    // chdir, the same name is another file and gets another connection.
    ( sqlite_pool_close_all )
    ?? ( env_cwd ) {
        T home → {
            : !v IoErr _c1 ( env_chdir ( string_data ( env_temp_dir ) ) )
            ( show `relative made` ( make_temp `nurl_sqlite_pooled_rel.db` `` ) )
            ( show `the same name, the same directory: reused` ( sees_temp `nurl_sqlite_pooled_rel.db` ) )
            : String sub ( tmp_path `nurl_sqlite_pooled_dir` )
            : !v IoErr _m ( dir_create ( string_data sub ) )
            : !v IoErr _c2 ( env_chdir ( string_data sub ) )
            ( show `the same name after a chdir: another file` ! ( sees_temp `nurl_sqlite_pooled_rel.db` ) )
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
