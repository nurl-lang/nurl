// pfile_std_streams_closed.nu — std/pfile.nu never hands out descriptor
// 0, 1 or 2.
//
// A process started with stdin closed gets the next file it opens on
// descriptor 0, and a child process has its standard streams written over
// 0, 1 and 2 (std/process dup2s its pipes there), so a file a child is to
// hold (pfile_keep_in_children), with the lock taken on it, would be
// closed in the child. pfile_open moves such a file to a descriptor from 3
// on: with stdin closed here, the file opened is past the standard
// streams, still closed on exec, and the lock taken through it is a lock
// another open of the file sees. On Windows a child's streams are handles
// given to it, not descriptors written over, and the file stays where the
// C runtime put it.
// requires: live

$ `stdlib/core/string.nu`
$ `stdlib/core/posix.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/pfile.nu`
$ `stdlib/ext/env.nu`

@ main → i {
    : String tp ( env_temp_dir )
    ( string_push_str tp `/nurl_pfile_std_streams_closed.lock` )
    : s path ( string_data tp )
    ? == ( posix_const `F_DUPFD_CLOEXEC` ) -1 {
        ( nurl_println `no standard stream is written over here: the file stays where it opened` )
        ^ 0
    } {}
    : i32 _c ( close # i32 0 )
    {
        : PFile f ?? ( pfile_open path PFILE_CREATE ) { T h → h F _ → { ( nurl_println `open failed` ) ^ 1 } }
        : i fd ( _pfile_fd f )
        ( nurl_println ? > fd 2 `stdin closed: the file is past the standard streams` `stdin closed: the file is on a standard stream` )
        : i fl ( fcntl fd ( posix_const `F_GETFD` ) 0 )
        ( nurl_println ? != 0 & fl ( posix_const `FD_CLOEXEC` ) `closed on exec` `not closed on exec` )
        ?? ( pfile_try_lock f ) {
            T got → ( nurl_println ? got `locked through it` `not locked` )
            F _ → ( nurl_println `lock error` )
        }
        : PFile g ?? ( pfile_open path PFILE_CREATE ) { T h → h F _ → { ( nurl_println `open failed` ) ^ 1 } }
        ?? ( pfile_try_lock g ) {
            T got → ( nurl_println ? got `another open: not held` `another open: held by another` )
            F _ → ( nurl_println `lock error` )
        }
    }
    ( file_delete path )
    ^ 0
}
