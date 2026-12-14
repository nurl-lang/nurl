// packages/ukcloud/guest/import.nu — the guest `ukcloud volume import`
// runs: it copies the tree baked into its own image (the directory
// being imported, `build_unikernel.sh --fs DIR`) into the volume mounted
// at /.ukcloud-import/volume, keeping each file's modification time, and exits 0 when
// every file arrived.
//
// Unikraft Cloud has no upload API for volumes; Unikraft's own tooling
// fills one the same way, with a helper instance that has the volume
// attached. The data travels inside this guest's image, through the
// account's registry — no port is opened and nothing listens.
//
// A blank volume is formatted (ext4) by the guest's mount layer before
// the copy (stdlib/fs/fsmount.nu).
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/ext/env.nu`

: ~ i g_files 0
: ~ i g_dirs 0
: ~ i g_bytes 0
: ~ i g_failed 0

@ __join s dir s name → String {
    : String p ( string_from dir )
    ? != 0 ( nurl_str_eq dir `/` ) {} { ( string_push_str p `/` ) }
    ( string_push_str p name )
    ^ p
}

@ __fail s what s path → v {
    ( nurl_print `import: ` ) ( nurl_print what ) ( nurl_print ` ` ) ( nurl_print path ) ( nurl_print `\n` )
    = g_failed + g_failed 1
}

// Copy archive directory `src` into volume directory `dst`.
@ copy_tree s src s dst → v {
    : ~ ( Vec String ) names ( vec_new [String] )
    : ~ b listed T
    ?? ( dir_list src ) { T v → { = names v } F _ → { = listed F } }
    ? ! listed { ( __fail `cannot list` src ) ^ } {}
    : ~ i k 0
    ~ < k ( vec_len [String] names ) {
        : s nm ( string_data ( vec_at [String] names k ) )
        : String sp ( __join src nm )
        // The volume's own mount point is not part of the tree (ukcloud
        // refuses a tree with an entry of this name at its top).
        ? && != 0 ( nurl_str_eq src `/` ) != 0 ( nurl_str_eq nm `.ukcloud-import` ) {} {
            : String dp ( __join dst nm )
            ?? ( fs_stat ( string_data sp ) ) {
                T st → {
                    ? ( stat_is_dir st ) {
                        : ~ b ok T
                        ? ( file_exists ( string_data dp ) ) {
                            // Merged into an existing directory — but a
                            // FILE of that name is a conflict, not a
                            // directory to merge into.
                            : b isd ?? ( fs_stat ( string_data dp ) ) { T ds → ( stat_is_dir ds ) F _ → F }
                            ? ! isd { ( __fail `a file is in the way of directory` ( string_data dp ) ) = ok F } {}
                        } {
                            ?? ( dir_create ( string_data dp ) ) { T _ → {} F _ → { ( __fail `cannot create directory` ( string_data dp ) ) = ok F } }
                        }
                        ? ok {
                            = g_dirs + g_dirs 1
                            ( copy_tree ( string_data sp ) ( string_data dp ) )
                        } {}
                    } {
                        ?? ( read_file_bytes ( string_data sp ) ) {
                            T b → {
                                : i n ( vec_len [u] b )
                                ?? ( write_file_bytes ( string_data dp ) b ) {
                                    T _ → {
                                        = g_files + g_files 1
                                        = g_bytes + g_bytes n
                                        ?? ( fs_set_times ( string_data dp ) . st mtime 0 . st mtime 0 T ) { T _ → {} F _ → ( __fail `cannot set the time of` ( string_data dp ) ) }
                                    }
                                    F _ → ( __fail `cannot write` ( string_data dp ) )
                                }
                            }
                            F _ → ( __fail `cannot read` ( string_data sp ) )
                        }
                    }
                }
                F _ → ( __fail `cannot stat` ( string_data sp ) )
            }
        }
        = k + k 1
    }
}

@ main → i {
    ? ! ( file_exists `/.ukcloud-import/volume` ) {
        // Say what the guest DID get, so a refusal can be acted on.
        ( nurl_print `import: no volume at /.ukcloud-import/volume (vfs.fstab: ` )
        ?? ( env_get `vfs.fstab` ) { T f → ( nurl_print ( string_data f ) ) F → ( nurl_print `none` ) }
        ( nurl_print `)\n` )
        ^ 2
    } {}
    ( copy_tree `/` `/.ukcloud-import/volume` )
    ( nurl_print `import: ` ) ( nurl_print_int g_files ) ( nurl_print ` files, ` )
    ( nurl_print_int g_dirs ) ( nurl_print ` directories, ` )
    ( nurl_print_int g_bytes ) ( nurl_print ` bytes, ` )
    ( nurl_print_int g_failed ) ( nurl_print ` failed\n` )
    ^ ? == g_failed 0 0 1
}
