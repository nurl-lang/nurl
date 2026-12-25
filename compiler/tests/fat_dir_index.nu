// fat_dir_index.nu — a FAT directory with an index in memory
// (stdlib/fs/fatfs.nu) is the directory on the disk: thousands of random
// creates, removes and renames, with names of every kind (short, long, of
// another case, that collide in their short name), in the root and in a
// directory that comes and goes. After each step a name is found, or not, as
// a list kept beside it says; now and then the whole listing is held against
// the list, and against the same volume mounted anew, which has no index.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/sort.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/cmp.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/hal/blockdev.nu`
$ `stdlib/fs/blkdev_file.nu`
$ `stdlib/fs/fat.nu`
$ `stdlib/fs/fatfs.nu`
$ `stdlib/fs/fatfmt.nu`

: Rng { i x }

@ rnd inout Rng g i n → i {
    = . g x & + * . g x 1103515245 12345 2147483647
    ^ % >> . g x 12 n
}

@ a_name inout Rng g → String {
    : String out ( string_new )
    : i kind ( rnd g 6 )
    ( string_push_str out ? == kind 0 `F` ? == kind 1 `a longer name number ` ? == kind 2 `Mixed` ? == kind 3 `x` ? == kind 4 `ein Ärgernis mit Umlauten und noch viel mehr Text dahinter, der nicht aufhört ` `collide-` )
    ( string_push_int out ( rnd g 120 ) )
    ? == 0 ( rnd g 2 ) { ( string_push_str out ? == 0 ( rnd g 2 ) `.txt` `.TXT` ) } {}
    ^ out
}

// Where the list holds `name` (in any case: ASCII only differs), or -1.
@ listed ( Vec String ) all String name → i {
    : String low ( string_to_lower ( string_clone name ) )
    : ~ i k 0
    ~ < k ( vec_len [String] all ) {
        ? ( string_eq ( string_to_lower ( string_clone ( vec_at [String] all k ) ) ) low ) { ^ k } {}
        = k + k 1
    }
    ^ -1
}

@ sorted ( Vec String ) names → String {
    ( sort_by [String] names \ String a String b → i { ^ ( cmp_string a b ) } )
    : String out ( string_new )
    ~ n names { ( string_append out n ) ( string_push_char out 10 ) }
    ^ out
}

@ listing s dir → String {
    : ( Vec String ) names ( vec_new [String] )
    : i h ( fatfs_open dir 0 )
    : ~ b more >= h 0
    ~ more {
        : String n ( string_new )
        = more ( fatfs_readdir h n )
        ? & more != ( string_get n 0 ) 46 { ( vec_push [String] names ( string_to_lower n ) ) } {}
    }
    ? >= h 0 { : i _c ( fatfs_close h ) } {}
    ^ ( sorted names )
}

@ expected ( Vec String ) all → String {
    : ( Vec String ) low ( vec_new [String] )
    ~ n all { ( vec_push [String] low ( string_to_lower ( string_clone n ) ) ) }
    ^ ( sorted low )
}

@ path s dir String name → String {
    : String p ( string_from dir )
    ( string_append p name )
    ^ p
}

@ touch s p → i {
    : i h ( fatfs_open p | | ( fo_rdwr ) ( fo_creat ) ( fo_excl ) )
    ? < h 0 { ^ h } {}
    ^ ( fatfs_close h )
}

: ~ i g_wrong 0

@ must b ok s what → v {
    ? ok { ^ } {}
    = g_wrong + g_wrong 1
    ? < g_wrong 10 { ( nurl_print what ) ( nurl_print `: WRONG\n` ) } {}
}

@ churn inout Rng g s dir ( Vec String ) all i steps i most → v {
    : ~ i k 0
    ~ < k steps {
        : String name ( a_name g )
        : String p ( path dir name )
        : i at ( listed all name )
        ( must == ( fatfs_exists ( string_data p ) ) >= at 0 `exists` )
        : i what ( rnd g 5 )
        ? | >= ( vec_len [String] all ) most == what 0 {
            : i rc ( fatfs_unlink ( string_data p ) )
            ( must == == rc 0 >= at 0 `unlink` )
            ? >= at 0 { : ?String _gone ( vec_remove [String] all at ) } {}
        } {
            ? & == what 1 >= at 0 {
                : String name2 ( a_name g )
                : i at2 ( listed all name2 )
                : i rc ( fatfs_rename ( string_data p ) ( string_data ( path dir name2 ) ) )
                ( must == rc 0 `rename` )
                ? != at at2 {
                    ? >= at2 0 { ( vec_put [String] all at2 ( string_clone name2 ) ) } { ( vec_push [String] all ( string_clone name2 ) ) }
                    : ?String _old ( vec_remove [String] all at )
                } {}
            } {
                : i rc ( touch ( string_data p ) )
                ( must == rc ? >= at 0 ( fe_exist ) 0 `create` )
                ? < at 0 { ( vec_push [String] all name ) } {}
            }
        }
        ( must == ( fatfs_exists ( string_data p ) ) >= ( listed all ( path `` ( string_from ( nurl_str_slice ( string_data p ) ( nurl_str_len dir ) - ( string_len p ) ( nurl_str_len dir ) ) ) ) ) 0 `exists after` )
        ? == 0 % k 97 { ( must ( string_eq ( listing dir ) ( expected all ) ) `listing` ) } {}
        = k + k 1
    }
}

@ layout s tag i sectors → v {
    : String img ( env_temp_dir )
    ( string_push_str img `/nurl_fat_index_` )
    ( string_push_str img tag )
    ( string_push_str img `.img` )
    : ~ i dev ( blkfile_create ( string_data img ) sectors )
    ( must ( fat_format dev `INDEX` ) `format` )
    ( must ( fat_mount dev T ) `mount` )
    : ~ Rng g @ Rng { 20261224 }
    : ( Vec String ) root ( vec_new [String] )
    ( churn g `/` root 1500 100 )
    : ~ i round 0
    ~ < round 3 {
        ( must == ( fatfs_mkdir `/sub` ) 0 `mkdir` )
        : ( Vec String ) sub ( vec_new [String] )
        ( churn g `/sub/` sub 1200 300 )
        ~ n sub { ( must == ( fatfs_unlink ( string_data ( path `/sub/` n ) ) ) 0 `empty it` ) }
        ( must == ( string_len ( listing `/sub` ) ) 0 `nothing left` )
        ( must == ( fatfs_rmdir `/sub` ) 0 `rmdir` )
        // The clusters it had are a file's now, then the next one's.
        ( churn g `/` root 200 100 )
        = round + round 1
    }
    ( fat_unmount )
    ( must ( fat_mount dev T ) `mount again` )
    ( must ( string_eq ( listing `/` ) ( expected root ) ) `what the disk says` )
    ( fat_unmount )
    ( blkfile_close dev )
    ? ?? ( env_get `NURL_KEEP_IMAGE` ) { T _ → F F → T } { ?? ( file_delete ( string_data img ) ) { T _ → {} F _ → {} } } {}
    ( nurl_print tag )
    ( nurl_print `: ` )
    ( nurl_print_int ( vec_len [String] root ) )
    ( nurl_println ` files left` )
}

// The short names given to long ones that begin alike: `~` and a number.
@ short_names → v {
    : String img ( env_temp_dir )
    ( string_push_str img `/nurl_fat_index_short.img` )
    : i dev ( blkfile_create ( string_data img ) 16384 )
    ( must ( fat_format dev `SHORT` ) `format` )
    ( must ( fat_mount dev T ) `mount` )
    : ~ i k 1
    ~ <= k 101 {
        : String p ( string_from `/reports of ` )
        ( string_push_int p k )
        ( string_push_str p `.text` )
        ( must == ( touch ( string_data p ) ) 0 `create` )
        : FatEnt e ( fatfs_lookup ( string_data p ) )
        ? | | == k 1 == k 10 == k 101 {
            : ( Vec u ) sec ( vec_zeroed [u] ( blk_sector_size ) )
            ( must & == ( fatfs_sync ) 0 ( blk_read dev sec 0 . e lba 1 ) `read it` )
            ( nurl_print ( string_data ( bytes_to_str ( bytes_slice sec . e off + . e off 11 ) ) ) )
            ( nurl_print `|\n` )
        } {}
        = k + k 1
    }
    ( fat_unmount )
    ( blkfile_close dev )
    ?? ( file_delete ( string_data img ) ) { T _ → {} F _ → {} }
}

@ main → i {
    ( short_names )
    ( layout `f16` 16384 )
    ( layout `f32` 81920 )
    ( nurl_print `wrong: ` )
    ( nurl_println_int g_wrong )
    ^ 0
}
