// tar_member_names.nu — a member's name is judged by one rule on every
// platform: relative, and no `..` between separators of either kind.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/ext/tar.nu`

@ try s dest s name → v {
    : ( Vec TarEntry ) es ( vec_new [TarEntry] )
    ( vec_push [TarEntry] es ( tar_entry_file name ( bytes_from_str `abc` ) ) )
    ( nurl_print name )
    ?? ( tar_unpack_entries es dest ) {
        T n → { ( nurl_println ` → written` ) }
        F e → { ( nurl_print ` → ` ) ( nurl_println ( tar_err_name e ) ) }
    }
}

@ main → i {
    : String root ( env_temp_dir )
    ?? ( fs_tempdir ( string_data root ) `nurl-tar-` ) {
        T dir → {
            : String dest ( path_join ( string_data dir ) `in` )
            ?? ( dir_create_all ( string_data dest ) ) { T _ → {} F _ → { ( nurl_println `no directory` ) } }
            : s d ( string_data dest )
            ( try d `plain.txt` )
            ( try d `sub/deep..er/x.txt` )
            ( try d `../up.txt` )
            ( try d `..\\up.txt` )
            ( try d `sub\\..\\..\\up.txt` )
            ( try d `sub/..\\../up.txt` )
            ( try d `/abs.txt` )
            ( try d `\\abs.txt` )
            ( try d `C:\\abs.txt` )
            ( try d `C:abs.txt` )
            : String up ( path_join ( string_data dir ) `up.txt` )
            ( nurl_println ? ( file_exists ( string_data up ) ) `something got out` `nothing got out` )
            ?? ( dir_remove_all ( string_data dir ) ) { T _ → {} F _ → {} }
        }
        F _ → { ( nurl_println `no temporary directory` ) }
    }
    ^ 0
}
