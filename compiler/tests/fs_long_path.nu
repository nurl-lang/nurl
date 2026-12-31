// A path of more than 260 characters, each name in it within what a name may
// have: made, written, read, listed, renamed, copied,
// entered and removed like any other, and so is a name of many more bytes than
// characters (AGORA-2228). A Windows program says in
// its manifest that it takes them (stdlib/runtime_core.c).
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/ext/env.nu`

@ say s what b good → v { ( nurl_print what ) ( nurl_println ? good ` ok` ` FAILED` ) }

@ done ! v IoErr r → b { ^ ?? r { T _ → T F _ → F } }

@ text_of s path → String { ^ ?? ( read_file path ) { T t → t F _ → ( string_new ) } }

@ vec_contains_text ( Vec String ) v s what → b {
    ~ x v { ? != 0 ( nurl_str_eq ( string_data x ) what ) { ^ T } {} }
    ^ F
}

@ main → i {
    : String top ?? ( fs_tempdir `` `nurl-long-` ) { T d → d F _ → { ( say `temporary directory` F ) ^ 1 } }
    // Six names of 60 characters.
    : ~ String dir ( string_clone top )
    : ~ i k 0
    ~ < k 6 {
        = dir ( path_join ( string_data dir ) `a-directory-whose-name-has-sixty-characters-in-it-0123456789` )
        = k + k 1
    }
    ( say `longer than 260` > ( string_len dir ) 360 )
    ( say `make` ( done ( dir_create_all ( string_data dir ) ) ) )
    : String one ( path_join ( string_data dir ) `one.txt` )
    : String two ( path_join ( string_data dir ) `two.txt` )
    ( say `write` ( done ( write_file ( string_data one ) `the text` ) ) )
    ( say `read` != 0 ( nurl_str_eq ( string_data ( text_of ( string_data one ) ) ) `the text` ) )
    ( say `exists` ( file_exists ( string_data one ) ) )
    ( say `size` ?? ( file_size ( string_data one ) ) { T n → == n 8 F _ → F } )
    ( say `stat` ?? ( fs_stat ( string_data one ) ) { T st → == . st size 8 F _ → F } )
    ( say `rename` ( done ( fs_rename ( string_data one ) ( string_data two ) ) ) )
    ( say `copy` ( done ( fs_copy_file ( string_data two ) ( string_data one ) ) ) )
    ( say `list` ?? ( dir_list ( string_data dir ) ) { T names → == ( vec_len [String] names ) 2 F _ → F } )
    ( say `within` ( path_within ( string_data top ) ( string_data one ) ) )
    ( say `canonical` ?? ( path_canonical ( path_new ( string_data one ) ) ) { T p → > ( path_len p ) 360 F → F } )
    : !String IoErr made ( fs_tempfile ( string_data dir ) `t-` )
    ( say `temporary file` ?? made { T p → ( file_exists ( string_data p ) ) F _ → F } )
    : ( Vec String ) found ?? ( fs_glob ( string_data ( path_join ( string_data dir ) `*.txt` ) ) ) { T v → v F _ → ( vec_new [String] ) }
    ( say `glob` == ( vec_len [String] found ) 2 )
    : String here ?? ( env_cwd ) { T c → c F _ → ( string_from `.` ) }
    ( say `enter` ( done ( env_chdir ( string_data dir ) ) ) )
    ( say `where` ?? ( env_cwd ) { T c → > ( string_len c ) 360 F _ → F } )
    ( say `read there` != 0 ( nurl_str_eq ( string_data ( text_of `two.txt` ) ) `the text` ) )
    ( say `leave` ( done ( env_chdir ( string_data here ) ) ) )
    // A name of 200 characters, 400 bytes (elsewhere a name has 255 bytes at
    // most), and one listed after it.
    : i many ? == 59 ( posix_const `PATH_LIST_SEPARATOR` ) 200 100
    : ~ String name ( string_from `three-` )
    = k 0
    ~ < k many { ( string_push_str name `ä` ) = k + k 1 }
    ( string_push_str name `.txt` )
    ( say `long name` ( done ( write_file ( string_data ( path_join ( string_data top ) ( string_data name ) ) ) `three` ) ) )
    ( say `and one more` ( done ( write_file ( string_data ( path_join ( string_data top ) `zzz.txt` ) ) `four` ) ) )
    ( say `both listed` ?? ( dir_list ( string_data top ) ) {
        T names → & == ( vec_len [String] names ) 3 ( vec_contains_text names ( string_data name ) )
        F _ → F
    } )
    ( say `remove` ( done ( file_delete ( string_data one ) ) ) )
    ( say `remove all` ( done ( dir_remove_all ( string_data top ) ) ) )
    ( say `gone` ! ( file_exists ( string_data top ) ) )
    ^ 0
}
