// pfile_lock.nu — std/pfile.nu's pfile_try_lock.
//
// The lock belongs to an open handle, so two opens of one file inside one
// process are two holders: the first takes the lock, the second is told
// another holder has it (without waiting), and once every copy of the
// first handle is gone (its descriptor closed) the second takes the lock.
// A second file is a lock of its own. A lock bars a second locker only:
// the file stays readable through other opens and can be renamed while
// it is held.
// requires: live

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/pfile.nu`
$ `stdlib/ext/env.nu`

@ tmp_path s name → String {
    : String p ( env_temp_dir )
    ( string_push_char p 47 )
    ( string_push_str p name )
    ^ p
}

@ verdict s label ! b IoErr r → v {
    ( nurl_print label )
    ?? r {
        T got → ( nurl_println ? got `held by this handle` `held by another` )
        F _ → ( nurl_println `error` )
    }
}

@ main → i {
    : String tp ( tmp_path `nurl_pfile_lock.lock` )
    : s path ( string_data tp )
    : String tq ( tmp_path `nurl_pfile_lock_other.lock` )
    : s other ( string_data tq )
    : String tm ( tmp_path `nurl_pfile_lock_moved.lock` )
    : s moved ( string_data tm )
    {
        : PFile second ?? ( pfile_open path PFILE_CREATE ) { T h → h F _ → { ( nurl_println `open failed` ) ^ 1 } }
        {
            : PFile first ?? ( pfile_open path PFILE_CREATE ) { T h → h F _ → { ( nurl_println `open failed` ) ^ 1 } }
            : PFile copy ( PFile_share first )
            ( verdict `first:         ` ( pfile_try_lock first ) )
            ( verdict `second:        ` ( pfile_try_lock second ) )
            // The lock keeps a second LOCKER off, not readers: the bytes
            // the holder wrote read back through any other open. (On
            // Windows, whose byte-range locks bar other handles' reads,
            // the lock sits above every offset a file reaches; hub hashes
            // its staging file through a fresh open while it holds it.)
            ?? ( pfile_write_at first ( slice_of_str `locked bytes` ) 0 ) {
                T _ → {}
                F _ → ( nurl_println `write failed` )
            }
            ?? ( read_file path ) {
                T txt → { ( nurl_print `read_file:     ` ) ( nurl_println ( string_data txt ) ) }
                F _ → ( nurl_println `read_file:     error` )
            }
            ?? ( pfile_read_vec_at second 0 6 ) {
                T v → {
                    : String head ( string_from_vec v )
                    ( nurl_print `second reads:  ` )
                    ( nurl_println ( string_data head ) )
                }
                F _ → ( nurl_println `second reads:  error` )
            }
            : PFile o ?? ( pfile_open other PFILE_CREATE ) { T h → h F _ → { ( nurl_println `open failed` ) ^ 1 } }
            ( verdict `another file:  ` ( pfile_try_lock o ) )
            // A held, locked file is renamed as on POSIX (Windows opens it
            // sharing delete): hub moves its finished staging file into
            // place before the handle goes.
            ?? ( fs_rename other moved ) {
                T _ → ( nurl_println `rename held:    ok` )
                F _ → ( nurl_println `rename held:    error` )
            }
        }
        ( verdict `second, after: ` ( pfile_try_lock second ) )
    }
    ( file_delete path )
    ( file_delete other )
    ( file_delete moved )
    ^ 0
}
