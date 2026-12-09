// pfile_hold.nu — std/pfile.nu's pfile_try_hold.
//
// A hold is the open file's, on every platform: the first try holds the
// file (made, as it was missing), a second try, inside the same process,
// finds another holder there, and once every copy of the first handle is
// gone the second takes it. A child keeps a hold on every platform
// (pfile_keep_in_children answers T: on POSIX it is flock(2), on Windows
// the file opened sharing nothing, whose handle a child inherits).
// requires: live

$ `stdlib/core/string.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/pfile.nu`

@ main → i {
    // (in the run's own working directory, which the test runners make
    // per test: a shared temporary path lets a concurrent run's delete
    // and re-make give this run a second file to hold)
    : s path `nurl_pfile_hold.lock`
    ( file_delete path )
    {
        : PFile first ?? ( pfile_try_hold path ) {
            T o → {
                ?? o {
                    T h → h
                    F → { ( nurl_println `first: held by another` ) ^ 1 }
                }
            }
            F _ → { ( nurl_println `first: error` ) ^ 1 }
        }
        ( nurl_println `first: held` )
        ( nurl_println ? ( file_exists path ) `the file was made` `no file` )
        ?? ( pfile_try_hold path ) {
            T o → { ?? o { T _ → ( nurl_println `second: held` ) F → ( nurl_println `second: another holder has it` ) } }
            F _ → ( nurl_println `second: error` )
        }
        ?? ( pfile_keep_in_children first ) {
            T kept → ( nurl_println ? kept `a child keeps it` `a child does not keep it` )
            F _ → ( nurl_println `keep: error` )
        }
    }
    ?? ( pfile_try_hold path ) {
        T o → { ?? o { T _ → ( nurl_println `after the first: held` ) F → ( nurl_println `after the first: another holder has it` ) } }
        F _ → ( nurl_println `after the first: error` )
    }
    ( file_delete path )
    ^ 0
}
