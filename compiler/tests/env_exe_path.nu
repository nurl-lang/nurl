// env_exe_path.nu — the running program finds its own file: the path is
// absolute, the file is there, and its name is the one the program was
// started under.

$ `stdlib/core/string.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/ext/env.nu`

@ say s what b ok → v { ( nurl_print what ) ( nurl_println ? ok `: yes` `: NO` ) }

@ main → i {
    ?? ( env_exe_path ) {
        T p → {
            : s path ( string_data p )
            ( say `absolute` ( path_is_absolute path ) )
            ( say `there` ( file_exists path ) )
            : String name ( path_basename path )
            : String started ( path_basename ( nurl_argv 0 ) )
            ( say `the name it was started under` ( string_starts_with name ( string_data started ) ) )
            : String dir ( path_dirname path )
            ( say `its directory is there` ?? ( fs_stat ( string_data dir ) ) { T st → ( stat_is_dir st ) F _ → F } )
        }
        F _ → { ( nurl_println `not known` ) }
    }
    ^ 0
}
