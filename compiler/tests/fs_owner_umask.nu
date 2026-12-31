// Test: whose a file is and what the umask leaves (std/fs), and whether what was
// printed has got out (core/io: flush_all). The same words on every system: where
// there are no owners or no umask, that is what is said to be right.
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`

@ say s what b ok → v { ( nurl_print what ) ( nurl_println ? ok `: yes` `: NO` ) }

@ mode_of String path → i { ^ ?? ( fs_lstat ( string_data path ) ) { T st → & ( stat_mode_bits st ) 511 F _ → -1 } }

@ main → i {
    : b windows > ( posix_const `O_BINARY` ) 0
    : String dir ?? ( fs_tempdir `` `nurl-owner-` ) { T d → d F _ → { ^ 1 } }
    : String file ( path_join ( string_data dir ) `file` )
    : String sub ( path_join ( string_data dir ) `sub` )
    : String link ( path_join ( string_data dir ) `link` )

    : i before ( fs_umask 63 )  // 077
    : b made ?? ( write_file ( string_data file ) `x` ) { T _ → T F _ → F }
    ?? ( dir_create ( string_data sub ) ) { T _ → {} F _ → {} }
    : i narrow ( fs_umask before )
    ( say `a new file is its owner's alone` & made | windows == ( mode_of file ) 384 )
    ( say `and a new directory` | windows == ( mode_of sub ) 448 )
    ( say `the umask that was set comes back` | windows == narrow 63 )
    ( say `and the one before it is set again` == ( fs_umask before ) before )

    : b same ?? ( fs_set_owner ( string_data file ) -1 -1 T ) { T _ → T F _ → F }
    ( say `an owner that stays` != same windows )
    : FileStat st ?? ( fs_lstat ( string_data file ) ) { T x → x F _ → { ^ 1 } }
    : b mine ?? ( fs_set_owner ( string_data file ) . st uid . st gid T ) { T _ → T F _ → F }
    ( say `one's own` != mine windows )
    // (Of a link it is the link's or what it leads to: this one leads nowhere.)
    ? ! windows {
        ?? ( fs_symlink `nowhere` ( string_data link ) ) { T _ → {} F _ → {} }
        ( say `a link's own` ?? ( fs_set_owner ( string_data link ) . st uid . st gid F ) { T _ → T F _ → F } )
        ( say `not what it leads to` ?? ( fs_set_owner ( string_data link ) . st uid . st gid T ) { T _ → F F e → ?? e { NotFound → T _ → F } } )
        ( say `none of what is not there` ?? ( fs_set_owner `/nonexistent/file` . st uid . st gid T ) { T _ → F F e → ?? e { NotFound → T _ → F } } )
    } { ( say `a link's own` T ) ( say `not what it leads to` T ) ( say `none of what is not there` T ) }

    // (What a list does is asked in packages/nurlbox/tests/cases.sh, which can make one.)
    ( say `no access control list, to be copied` ?? ( fs_copy_acl ( string_data file ) ( string_data sub ) ) { T _ → T F _ → F } )
    ( say `none from what is not there` ?? ( fs_copy_acl `/nonexistent/file` ( string_data file ) ) { T _ → windows F e → ?? e { NotFound → T _ → F } } )

    ( say `what was printed is out` ( flush_all ) )
    ?? ( dir_remove_all ( string_data dir ) ) { T _ → {} F _ → {} }
    ^ 0
}
