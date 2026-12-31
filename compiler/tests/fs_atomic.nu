$ `stdlib/std/fs.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/std/process.nu`

@ ensure b condition s message → v {
    ? ! condition { ( nurl_panic message ) } {}
}

// Windows: a tool of the system's own (another of its name may come first on
// the PATH), and what it printed.
@ system_tool s name ( Vec s ) args → String {
    : String tool ( env_var_or `SystemRoot` `C:\\Windows` )
    ( string_push_str tool `\\System32\\` )
    ( string_push_str tool name )
    ^ ?? ( process_run ( string_data tool ) args `` ) { T o → ( string_from ( output_stdout o ) ) F _ → { ( nurl_panic `a tool of Windows did not run` ) } }
}

// Windows: do the user this runs as and SYSTEM, and nobody else, have every
// right to `path`, by entries of the kind `flags`? Asked by their identifiers,
// in the notation of a security descriptor, which is the same in every
// language; `scratch` is a file to write.
@ is_private s path s flags s scratch → !b IoErr {
    : ( Vec s ) ask ( vec_new [s] )
    ( vec_push [s] ask `/user` ) ( vec_push [s] ask `/fo` ) ( vec_push [s] ask `csv` ) ( vec_push [s] ask `/nh` )
    : String user ( system_tool `whoami.exe` ask )
    : i at ( nurl_str_find ( string_data user ) `S-1-` )
    ( ensure >= at 0 `whoami names an identifier` )
    : ~ i end at
    ~ != ( string_get user end ) 34 { = end + end 1 }
    : String me ( string_substr user at - end at )

    : ( Vec s ) save ( vec_new [s] )
    ( vec_push [s] save path ) ( vec_push [s] save `/save` ) ( vec_push [s] save scratch )
    : String _said ( system_tool `icacls.exe` save )
    // (UTF-16, and nothing in it outside ASCII but the name's line.)
    : String list ( string_new )
    : ( Vec u ) wide \ ( read_file_bytes scratch )
    ~ c wide { ? != c 0 { ( string_push_char list # i c ) } {} }

    : String mine ( string_from flags )
    ( string_push_str mine `;FA;;;` )
    : String systems ( string_clone mine )
    ( string_push_str systems `SY)` )
    // (The administrator every machine has goes by two letters.)
    ( string_push_str mine ? ( string_ends_with me `-500` ) `LA` ( string_data me ) )
    ( string_push_char mine 41 )
    ^ @ !b IoErr { T & == 2 ( string_count list `(` ) & == 1 ( string_count list ( string_data mine ) ) == 1 ( string_count list ( string_data systems ) ) }
}

// Windows: the access list of `path`, in that notation, but for the flag AI, which
// tells only which way of making lists has made this one.
@ access_of s path s scratch → !String IoErr {
    : ( Vec s ) save ( vec_new [s] )
    ( vec_push [s] save path ) ( vec_push [s] save `/save` ) ( vec_push [s] save scratch )
    : String _said ( system_tool `icacls.exe` save )
    : String list ( string_new )
    : ( Vec u ) wide \ ( read_file_bytes scratch )
    ~ c wide { ? != c 0 { ( string_push_char list # i c ) } {} }
    : i at ( nurl_str_find ( string_data list ) `D:` )
    ( ensure >= at 0 `icacls saves a list` )
    : String all ( string_substr list at - ( string_len list ) at )
    ^ @ !String IoErr { T ( string_replace ( string_replace all `D:AI` `D:` ) `D:PAI` `D:P` ) }
}

// …and without what tells whether an entry came from the directory: the system finds that
// by comparing with the directory the file is in, and a file that waits is in another one.
@ entries_of String list → String { ^ ( string_replace ( string_replace list `;ID;` `;;` ) `D:P` `D:` ) }

// Windows: a file that waits in the private `directory` takes the list of one that it
// is to replace, and in its place has it whole: one that came from the directory, one of
// its own, and one that is marked as the directory's.
@ lists_are_copied s directory s scratch → !v IoErr {
    : String waits ( path_join directory `waits` )
    : String place ( string_from `.nurl-fs-atomic-place` )
    ; { ?? ( file_delete ( string_data place ) ) { T _ → {} F _ → {} } }
    : ~ i way 0
    ~ < way 3 {
        \ ( write_file ( string_data place ) `old` )
        ? > way 0 {
            : ( Vec s ) ask ( vec_new [s] )
            ( vec_push [s] ask ( string_data place ) )
            ? == way 1 { ( vec_push [s] ask `/inheritance:d` ) ( vec_push [s] ask `/grant` ) ( vec_push [s] ask `*S-1-1-0:R` ) } { ( vec_push [s] ask `/reset` ) }
            : String _said ( system_tool `icacls.exe` ask )
        } {}
        : String was \ ( access_of ( string_data place ) scratch )
        ? == way 1 { ( ensure > ( string_count was `WD)` ) 0 `everyone is on the list` ) } {}
        \ ( write_file ( string_data waits ) `new` )
        ( ensure ! ( string_eq ( entries_of was ) ( entries_of \ ( access_of ( string_data waits ) scratch ) ) ) `what waits is private` )
        \ ( fs_copy_acl ( string_data place ) ( string_data waits ) )
        : String has \ ( access_of ( string_data waits ) scratch )
        ? ( string_eq ( entries_of was ) ( entries_of has ) ) {} { ( nurl_eprintln ( string_data was ) ) ( nurl_eprintln ( string_data has ) ) }
        ( ensure ( string_eq ( entries_of was ) ( entries_of has ) ) `the list is copied` )
        \ ( fs_rename ( string_data waits ) ( string_data place ) )
        : String now \ ( access_of ( string_data place ) scratch )
        ? ( string_eq was now ) {} { ( nurl_eprintln ( string_data was ) ) ( nurl_eprintln ( string_data now ) ) }
        ( ensure ( string_eq was now ) `in its place it is the same list` )
        \ ( file_delete ( string_data place ) )
        = way + way 1
    }
    ^ @ !v IoErr { T 0 }
}

@ exercise → !v IoErr {
    : String directory \ ( fs_tempdir `.` `.nurl-fs-atomic-` )
    ; { ( string_free directory ) }
    ; { ?? ( dir_remove_all ( string_data directory ) ) { T _ → {} F _ → {} } }
    : String other \ ( fs_tempdir `.` `.nurl-fs-atomic-` )
    ; { ( string_free other ) }
    ; { ?? ( dir_remove_all ( string_data other ) ) { T _ → {} F _ → {} } }
    ( ensure == 0 ( nurl_str_eq ( string_data directory ) ( string_data other ) ) `unique directory names` )
    : FileStat info \ ( fs_stat ( string_data directory ) )
    ( ensure ( stat_is_dir info ) `tempdir exists before return` )
    : String os ( env_var_or `OS` `` )
    : b windows != 0 ( nurl_str_eq ( string_data os ) `Windows_NT` )
    : String scratch ( path_join ( string_data other ) `access` )
    ? windows {
        // By entries of its own: an inherited one has ID among its flags.
        ( ensure \ ( is_private ( string_data directory ) `(A;OICI` ( string_data scratch ) ) `private directory access list` )
        \ ( lists_are_copied ( string_data directory ) ( string_data scratch ) )
    } {
        ( ensure == ( stat_mode_bits info ) 448 `private directory permissions` )
    }
    ( string_free os )
    : String source ( path_join ( string_data directory ) `source` )
    ; { ( string_free source ) }
    : String dest ( path_join ( string_data directory ) `destination` )
    ; { ( string_free dest ) }
    : String missing ( path_join ( string_data directory ) `missing` )
    ; { ( string_free missing ) }
    \ ( write_file ( string_data source ) `complete replacement` )
    ? windows { ( ensure \ ( is_private ( string_data source ) `(A;ID` ( string_data scratch ) ) `a file in a private directory is private` ) } {}
    \ ( write_file ( string_data dest ) `previous` )
    ?? ( fs_rename ( string_data missing ) ( string_data dest ) ) {
        T _ → { ( nurl_panic `missing source must fail` ) }
        F _ → {}
    }
    : String previous \ ( read_file ( string_data dest ) )
    ( ensure != 0 ( nurl_str_eq ( string_data previous ) `previous` ) `rename failure preserves destination` )
    ( string_free previous )
    \ ( fs_rename ( string_data source ) ( string_data dest ) )
    ( ensure ! ( file_exists ( string_data source ) ) `rename consumed source` )
    : String complete \ ( read_file ( string_data dest ) )
    ( ensure != 0 ( nurl_str_eq ( string_data complete ) `complete replacement` ) `rename publishes complete contents` )
    ( string_free complete )
    \ ( fs_copy_file ( string_data dest ) ( string_data source ) )
    : String copied \ ( read_file ( string_data source ) )
    ( ensure != 0 ( nurl_str_eq ( string_data copied ) `complete replacement` ) `copy contents` )
    ( string_free copied )
    // Onto itself, by its own name and by another one: an error, and it stays.
    : String again ( path_join ( string_data directory ) `again` )
    \ ( fs_link ( string_data source ) ( string_data again ) )
    : FileStat one \ ( fs_stat ( string_data source ) )
    ( ensure ( stat_same one \ ( fs_stat ( string_data again ) ) ) `two names of one file` )
    ( ensure ! ( stat_same one \ ( fs_stat ( string_data dest ) ) ) `two files` )
    : ~ i way 0
    ~ < way 2 {
        : String onto ? == way 0 ( string_clone source ) ( string_clone again )
        ?? ( fs_copy_file ( string_data source ) ( string_data onto ) ) {
            T _ → { ( nurl_panic `a copy onto itself must fail` ) }
            F e → { ?? e { AlreadyExists → {} _ → { ( nurl_panic `a copy onto itself, classified` ) } } }
        }
        = way + way 1
    }
    // A directory cannot be copied: what it was to go to stays.
    ?? ( fs_copy_file ( string_data other ) ( string_data source ) ) {
        T _ → { ( nurl_panic `a directory's bytes must fail` ) }
        F _ → {}
    }
    : String kept \ ( read_file ( string_data source ) )
    ( ensure != 0 ( nurl_str_eq ( string_data kept ) `complete replacement` ) `a copy that fails empties nothing` )
    ?? ( fs_copy_file ( string_data other ) ( string_data missing ) ) {
        T _ → { ( nurl_panic `directory read must fail` ) }
        F _ → {}
    }
    ? ( file_exists `/dev/full` ) {
        ?? ( fs_copy_file ( string_data source ) `/dev/full` ) {
            T _ → { ( nurl_panic `buffered write close must fail` ) }
            F e → { ?? e { WriteFailed → {} _ → { ( nurl_panic `write failure classification` ) } } }
        }
    } {}
    ?? ( fs_tempdir ( string_data missing ) `unreachable-` ) {
        T leaked → { ( string_free leaked ) ( nurl_panic `non-directory parent must fail` ) }
        F _ → {}
    }
    ^ @ !v IoErr { T 0 }
}

@ main → i {
    ?? ( exercise ) {
        T _ → { ( nurl_println `fs atomic: ok` ) ^ 0 }
        F e → { ( nurl_eprintln ( io_err_msg e ) ) ^ 1 }
    }
}
