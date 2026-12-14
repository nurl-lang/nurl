// Test: ext4 — stdlib/fs/ext4fmt.nu (making one), ext4*.nu (the format,
// directories, the journal) and ext4fs.nu (files and directories), and
// the mount table in fsmount.nu with its `vfs.fstab` parser — all over
// stdlib/fs/blkdev_file.nu.
//
// What lives here is the behaviour a golden can pin: sizes, contents,
// error numbers, what survives a remount and what a power cut leaves.
// The on-disk format itself is judged by programs that share no code
// with this one: tools/ext4_gate.sh reads mkfs.ext4's images in every
// layout the driver claims and hands everything the driver writes to
// e2fsck and debugfs; unikernel/tests/ext4_gate.sh does it in a guest.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/fs/blkdev_file.nu`
$ `stdlib/fs/fsmount.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/random.nu`
$ `stdlib/std/bytes.nu`

// Every NO counts: main exits 1 when there was one, so a run that only
// checks the exit status (the sanitizer runner) fails too.
: ~ i g_failed 0

@ ck b ok s name → v {
    ( nurl_print name )
    ( nurl_print ? ok `: YES\n` `: NO\n` )
    ? ! ok { = g_failed + g_failed 1 } {}
}

@ ckn i got i want s name → v {
    ( nurl_print name )
    ( nurl_print ? == got want `: YES\n` `: NO (` )
    ? != got want {
        = g_failed + g_failed 1
        ( nurl_print_int got )
        ( nurl_print ` want ` )
        ( nurl_print_int want )
        ( nurl_print `)\n` )
    } {}
}

// This run's own directory for its images: two runs at once (the
// sanitizer runner's) must not truncate each other's mounted devices.
@ make_run_dir → String {
    : String d ( env_temp_dir )
    ( string_push_str d `/nurl_ext4_` )
    : String hex ( bytes_to_hex ( rand_bytes 8 ) )
    ( string_push_str d ( string_data hex ) )
    : b _m ?? ( dir_create ( string_data d ) ) { T _ → T F _ → F }
    ^ d
}

@ img String rd s tag → String {
    : String p ( string_from ( string_data rd ) )
    ( string_push_str p `/` )
    ( string_push_str p tag )
    ( string_push_str p `.img` )
    ^ p
}

@ pat i seed i k → u { ^ # u & + * seed 131 * k 7 255 }

// Write `n` pattern bytes at `off` of `path` on volume `vol`.
@ put i vol s path i off i n i seed → i {
    : i h ( e4fs_open vol path | ( e4fs_o_wronly ) ( e4fs_o_creat ) )
    ? < h 0 { ^ h } {}
    : i s ( e4fs_seek h off 0 )
    ? < s 0 { ^ s } {}
    : ( Vec u ) b ( vec_with_cap [u] n )
    : ~ i k 0
    ~ < k n { ( vec_push [u] b ( pat seed + off k ) ) = k + k 1 }
    : i w ( e4fs_write h b 0 n )
    : i c ( e4fs_close h )
    ? < w 0 { ^ w } {}
    ^ c
}

// Does `path` hold exactly `n` bytes of the pattern (with `hole` zero
// bytes before `off`)?
@ check i vol s path i off i n i seed → b {
    : i h ( e4fs_open vol path 0 )
    ? < h 0 { ^ F } {}
    : ( Vec u ) b ( vec_new [u] )
    : i got ( e4fs_read h b + off n )
    : i _c ( e4fs_close h )
    ? != got + off n { ^ F } {}
    : ~ i k 0
    ~ < k off { ? != # i ( vec_at [u] b k ) 0 { ^ F } {} = k + k 1 }
    ~ < k + off n { ? != ( vec_at [u] b k ) ( pat seed k ) { ^ F } {} = k + k 1 }
    ^ T
}

// Do bytes [off, off + n) of `path` hold seed `seed`'s pattern?
@ range_is i vol s path i off i n i seed → b {
    : i h ( e4fs_open vol path 0 )
    ? < h 0 { ^ F } {}
    : i _s ( e4fs_seek h off 0 )
    : ( Vec u ) b ( vec_new [u] )
    : i got ( e4fs_read h b n )
    : i _c ( e4fs_close h )
    ? != got n { ^ F } {}
    : ~ i k 0
    ~ < k n { ? != ( vec_at [u] b k ) ( pat seed + off k ) { ^ F } {} = k + k 1 }
    ^ T
}

// Is `path` absent — ENOENT, not some other failure to look?
@ absent i vol s path → b { ^ == . ( e4fs_stat vol path T ) err ( fs_enoent ) }

@ text i vol s path s want → b {
    : i h ( e4fs_open vol path 0 )
    ? < h 0 { ^ F } {}
    : ( Vec u ) b ( vec_new [u] )
    : i got ( e4fs_read h b 4096 )
    : i _c ( e4fs_close h )
    : String s ( string_from_vec b )
    ^ != 0 ( nurl_str_eq ( string_data s ) want )
}

@ size_of i vol s path → i {
    : E4Stat st ( e4fs_stat vol path T )
    ? < . st err 0 { ^ . st err } {}
    ^ . st size
}

@ count_dir i vol s path → i {
    : i h ( e4fs_open vol path ( e4fs_o_directory ) )
    ? < h 0 { ^ h } {}
    : String nm ( string_new )
    : ~ i n 0
    ~ > ( e4fs_readdir h nm T ) 0 { = n + n 1 }
    : i _c ( e4fs_close h )
    ^ n
}

@ files i vol → v {
    // ── names and bytes ──
    ( ckn ( put vol `/hello.txt` 0 5 1 ) 0 `small file written` )
    ( ck ( check vol `/hello.txt` 0 5 1 ) `small file read back` )
    ( ckn ( put vol `/big.bin` 0 300000 2 ) 0 `300 kB file written` )
    ( ck ( check vol `/big.bin` 0 300000 2 ) `300 kB file read back` )
    ( ckn ( put vol `/big.bin` 4000 9000 11 ) 0 `overwrite across blocks` )
    ( ck ( range_is vol `/big.bin` 4000 9000 11 ) `the overwritten range has the new bytes` )
    ( ck ( range_is vol `/big.bin` 0 4000 2 ) `the bytes before it are the old ones` )
    ( ck ( range_is vol `/big.bin` 13000 287000 2 ) `and so are the bytes after it` )
    ( ckn ( put vol `/big.bin` 4000 9000 2 ) 0 `overwritten back` )
    ( ck ( check vol `/big.bin` 0 300000 2 ) `the whole file is the first pattern again` )
    ( ckn ( put vol `/sparse.bin` 5000000 10 3 ) 0 `write far past the end` )
    ( ckn ( size_of vol `/sparse.bin` ) 5000010 `sparse size` )
    ( ck ( check vol `/sparse.bin` 5000000 10 3 ) `the hole reads as zeros` )
    ( ckn ( e4fs_mkdir vol `/var` ) 0 `mkdir` )
    ( ckn ( e4fs_mkdir vol `/var/log` ) 0 `mkdir nested` )
    ( ckn ( e4fs_mkdir vol `/var` ) ( fs_eexist ) `mkdir twice is EEXIST` )
    ( ckn ( put vol `/var/log/boot.log` 0 100 4 ) 0 `nested file` )
    : ~ i k 0
    : ~ i made 0
    ~ < k 30 {
        : String nm ( string_from `/var/log/entry-with-a-longer-name-` )
        ( string_push_int nm k )
        ? == ( put vol ( string_data nm ) 0 + 1 % k 50 k ) 0 { = made + made 1 } {}
        = k + k 1
    }
    ( ckn made 30 `30 files in one directory (it grows past a block)` )
    ( ckn ( count_dir vol `/var/log` ) 31 `readdir sees all of them` )
    ( ckn ( size_of vol `/var/log/entry-with-a-longer-name-17` ) 18 `one of them by name` )
    ( ck > ( size_of vol `/var/log` ) 1024 `the directory grew past one block` )
    // ── errors ──
    ( ckn ( e4fs_open vol `/nope` 0 ) ( fs_enoent ) `open of a missing file is ENOENT` )
    ( ckn ( e4fs_open vol `/hello.txt` | | ( e4fs_o_wronly ) ( e4fs_o_creat ) ( e4fs_o_excl ) ) ( fs_eexist ) `O_EXCL on an existing file is EEXIST` )
    ( ckn ( e4fs_open vol `/hello.txt/x` 0 ) ( fs_enotdir ) `a file as a directory is ENOTDIR` )
    ( ckn ( e4fs_rmdir vol `/var` ) ( fs_enotempty ) `rmdir of a full directory is ENOTEMPTY` )
    ( ckn ( e4fs_unlink vol `/var` ) ( fs_eisdir ) `unlink of a directory is EISDIR` )
    // ── renames ──
    ( ckn ( e4fs_rename vol `/hello.txt` `/var/hi.txt` ) 0 `rename into a directory` )
    ( ck ( check vol `/var/hi.txt` 0 5 1 ) `the renamed file reads` )
    ( ckn ( e4fs_rename vol `/var/log` `/logs` ) 0 `rename a directory to a new parent` )
    ( ckn ( count_dir vol `/logs` ) 31 `its entries came along` )
    ( ck ( e4fs_is_dir vol `/logs/..` ) `its .. is a directory` )
    ( ckn ( e4fs_rename vol `/var` `/var/sub` ) ( fs_einval ) `a directory under itself is EINVAL` )
    ( ckn ( put vol `/a.txt` 0 7 5 ) 0 `a.txt` )
    ( ckn ( put vol `/b.txt` 0 9 6 ) 0 `b.txt` )
    ( ckn ( e4fs_rename vol `/a.txt` `/b.txt` ) 0 `rename over an existing file` )
    ( ck ( check vol `/b.txt` 0 7 5 ) `the target now has the moved bytes` )
    ( ck ( absent vol `/a.txt` ) `the old name is gone` )
    // ── truncation ──
    ( ckn ( e4fs_truncate vol `/big.bin` 70001 ) 0 `truncate down` )
    ( ck ( check vol `/big.bin` 0 70001 2 ) `what is kept reads the same` )
    ( ckn ( e4fs_truncate vol `/big.bin` 80000 ) 0 `truncate up` )
    : i h ( e4fs_open vol `/big.bin` 0 )
    : ( Vec u ) tail ( vec_new [u] )
    : i _s ( e4fs_seek h 70001 0 )
    : i got ( e4fs_read h tail 10000 )
    : i _c ( e4fs_close h )
    : ~ b zero T
    = k 0
    ~ < k got { ? != # i ( vec_at [u] tail k ) 0 { = zero F } {} = k + k 1 }
    ( ck && == got 9999 zero `the regrown tail reads as zeros` )
    // ── `.` and `..` are not names to remove ──
    ( ckn ( e4fs_rmdir vol `/var/.` ) ( fs_einval ) `rmdir of . is EINVAL` )
    ( ckn ( e4fs_unlink vol `/var/..` ) ( fs_einval ) `unlink of .. is EINVAL` )
    ( ckn ( e4fs_rename vol `/var/.` `/x` ) ( fs_einval ) `rename of . is EINVAL` )
    // ── a file unlinked while open lives until it closes ──
    : i fb ( e4fs_free_blocks vol )
    ( ckn ( put vol `/tmp.bin` 0 200000 9 ) 0 `a scratch file` )
    : i th ( e4fs_open vol `/tmp.bin` ( e4fs_o_rdwr ) )
    ( ckn ( e4fs_unlink vol `/tmp.bin` ) 0 `unlinked while open` )
    ( ck ( absent vol `/tmp.bin` ) `its name is gone` )
    : ( Vec u ) tb ( vec_new [u] )
    ( ckn ( e4fs_read th tb 100 ) 100 `the open handle still reads it` )
    ( ck == ( vec_at [u] tb 7 ) ( pat 9 7 ) `with its bytes` )
    ( ck < ( e4fs_free_blocks vol ) fb `its blocks are still held` )
    ( ckn ( e4fs_close th ) 0 `the last close` )
    ( ckn ( e4fs_free_blocks vol ) fb `the blocks came back at the close` )
    // ── unlink gives the blocks back ──
    : i free0 ( e4fs_free_blocks vol )
    ( ckn ( e4fs_unlink vol `/sparse.bin` ) 0 `unlink` )
    ( ck > ( e4fs_free_blocks vol ) free0 `its blocks are free again` )
}

@ main → i {
    ( e4_format_set_time 1765000000 )
    : String rd ( make_run_dir )
    : String p1 ( img rd `one` )
    : i dev ( blkfile_create ( string_data p1 ) 65536 )  // 32 MiB
    ( ck >= dev 0 `device created` )
    ( ckn ( e4_format dev `NURLTEST` ) 0 `formatted` )
    : i vol ( e4_mount dev T )
    ( ck >= vol 0 `mounted` )
    ( e4_set_time vol 1765000000 )
    ( ck ( e4_writable vol ) `writable` )
    ( files vol )
    ( ckn ( e4_unmount vol ) 0 `unmounted` )

    // ── it survives a remount, read-only ──
    : i vro ( e4_mount dev F )
    ( ck >= vro 0 `mounted read-only` )
    ( ck ( check vro `/var/hi.txt` 0 5 1 ) `content survived the remount` )
    ( ckn ( count_dir vro `/logs` ) 31 `the directory survived` )
    ( ckn ( put vro `/nope.txt` 0 1 1 ) ( fs_erofs ) `read-only refuses a create` )
    ( ckn ( e4fs_unlink vro `/b.txt` ) ( fs_erofs ) `read-only refuses an unlink` )
    ( ckn ( e4_unmount vro ) 0 `unmounted again` )

    // ── a power cut ──
    // A file written and closed is committed. Then the device stops
    // writing mid-way through a second one and the volume is abandoned
    // without an unmount; the next mount replays the journal.
    : i vc ( e4_mount dev T )
    ( ckn ( put vc `/before.txt` 0 4000 7 ) 0 `written before the cut` )
    ( blkfile_cut_after 3 )
    : i _p ( put vc `/during.txt` 0 50000 8 )
    ( ck > ( blkfile_cut_dropped ) 0 `the cut dropped writes` )
    ( e4fs_forget_vol vc )
    ( e4_abandon vc )
    ( blkfile_close dev )
    ( blkfile_cut_after - 0 1 )
    : i dev2 ( blkfile_open ( string_data p1 ) T )
    : i vr ( e4_mount dev2 T )
    ( ck >= vr 0 `mounted after the cut (journal replayed)` )
    ( ck ( check vr `/before.txt` 0 4000 7 ) `what was committed is intact` )
    ( ck | ( absent vr `/during.txt` ) ( check vr `/during.txt` 0 50000 8 ) `what was not is absent or whole` )
    ( ckn ( e4_unmount vr ) 0 `clean unmount after recovery` )
    ( blkfile_close dev2 )

    // ── vfs.fstab: two volumes, one of them blank ──
    : String pa ( img rd `www` )
    : String pb ( img rd `data` )
    : i da ( blkfile_create ( string_data pa ) 32768 )
    : i db ( blkfile_create ( string_data pb ) 32768 )
    ( ckn da 0 `bd0 is device 0` )
    ( ckn db 1 `bd1 is device 1` )
    ( ckn ( e4_format da `` ) 0 `bd0 formatted` )
    : i m0 ( fsm_mount da `/www` 0 T F )
    ( ck >= m0 0 `bd0 at /www` )
    ( ckn ( fsm_open `/www/index.html` 65 ) 0 `a file made through the mount table` )
    ( ckn ( fsm_close 0 ) 0 `closed` )
    ( ckn ( fsm_unmount_all ) 0 `unmounted all` )
    ( ckn ( fsm_fstab `bd0:/www:ext4:1:discard:mkmp bd1:/data:ext4:0:discard:mkmp` ) 2 `fstab mounted both` )
    ( ckn ( fsm_stat `/www/index.html` ) 1 `/www/index.html is a file` )
    ( ckn ( fsm_stat `/data/lost+found` ) 2 `the blank volume was formatted` )
    ( ckn ( fsm_stat `/` ) 2 `/ is a synthetic directory` )
    ( ck ( fsm_owns `/www/x` ) `/www/x belongs to the volume` )
    ( ck ! ( fsm_owns `/etc/x` ) `/etc/x does not` )
    ( ckn ( fsm_mkdir `/www/new` ) ( fs_erofs ) `flags bit 0 is read-only` )
    ( ckn ( fsm_mkdir `/data/new` ) 0 `the other volume is writable` )
    ( ckn ( fsm_rename `/data/new` `/www/new` ) ( fs_exdev ) `a rename across volumes is EXDEV` )
    : i dh ( fsm_opendir `/` )
    : String nm ( string_new )
    : ~ i seen 0
    ~ > ( fsm_readdir dh nm ) 0 { = seen + seen 1 }
    : i _cd ( fsm_close dh )
    ( ckn seen 2 `ls / shows the two mount points` )
    ( ckn ( fsm_unmount_all ) 0 `unmounted all again` )
    // A volume at `/` and another below a directory the first lacks: the
    // root's listing shows its own names AND the mount point's parent.
    ( ckn ( fsm_fstab `bd0:/:ext4 bd1:/x/y:ext4` ) 2 `a root volume and one at /x/y` )
    ( ckn ( fsm_stat `/x` ) 2 `/x, missing on the root volume, is a directory` )
    : i rh ( fsm_opendir `/` )
    : ~ b saw_x F
    : ~ b saw_idx F
    ~ > ( fsm_readdir rh nm ) 0 {
        ? != 0 ( nurl_str_eq ( string_data nm ) `x` ) { = saw_x T } {}
        ? != 0 ( nurl_str_eq ( string_data nm ) `index.html` ) { = saw_idx T } {}
    }
    : i _cr ( fsm_close rh )
    ( ck && saw_x saw_idx `ls / shows the volume's file and the mount point's parent` )
    // Made on the root volume too, `/x` is still listed once, as a
    // directory; with a mount point below it, it is not empty.
    ( ckn ( fsm_mkdir `/x` ) 0 `/x made on the root volume` )
    : i rh2 ( fsm_opendir `/` )
    : ~ i nx 0
    : ~ b xdir F
    ~ > ( fsm_readdir rh2 nm ) 0 {
        ? != 0 ( nurl_str_eq ( string_data nm ) `x` ) { = nx + nx 1 = xdir ( fsm_dirent_is_dir ) } {}
    }
    : i _cr2 ( fsm_close rh2 )
    ( ck && == nx 1 xdir `ls / gives x once, as a directory` )
    ( ckn ( fsm_rmdir `/x` ) ( fs_enotempty ) `rmdir of a mount point's parent is ENOTEMPTY` )
    ( ckn ( fsm_mkdir `/e` ) 0 `an empty directory` )
    ( ckn ( fsm_rename `/e` `/x` ) ( fs_enotempty ) `nor is it replaced by a rename` )
    ( ckn ( fsm_rename `/x` `/z` ) ( fs_ebusy ) `nor moved away from its mount` )
    ( ckn ( fsm_rename `/x` `//x/` ) 0 `a rename onto itself is still a no-op` )
    : i fh0 ( fsm_open `/f` 65 )
    : i _cf0 ( fsm_close fh0 )
    ( ckn ( fsm_rename `/f` `/x` ) ( fs_eisdir ) `a file onto it is EISDIR` )
    ( ckn ( fsm_unmount_all ) 0 `unmounted` )
    // A FILE on the root volume under a mount point's ancestor's name:
    // the name is a directory, and the hidden file is never touched.
    ( ckn ( fsm_fstab `bd0:/:ext4` ) 1 `the root volume alone` )
    : i sf ( fsm_open `/srv` 65 )
    : i _sc ( fsm_close sf )
    ( ckn ( fsm_truncate `/srv` 6 ) 0 `a six-byte file /srv` )
    ( ckn ( fsm_unmount_all ) 0 `unmounted` )
    ( ckn ( fsm_fstab `bd0:/:ext4 bd1:/srv/data:ext4` ) 2 `and a volume at /srv/data` )
    ( ckn ( fsm_stat `/srv` ) 2 `/srv is a directory` )
    ( ckn ( fsm_stat_field ( fsm_st_ino ) ) 0 `with none of the hidden file's identity` )
    ( ckn ( fsm_open `/srv` 513 ) ( fs_eisdir ) `opening it to write is EISDIR` )
    ( ckn ( fsm_truncate `/srv` 0 ) ( fs_eisdir ) `truncating it is EISDIR` )
    ( ckn ( fsm_unlink `/srv` ) ( fs_eisdir ) `unlinking it is EISDIR` )
    ( ckn ( fsm_utime `/srv` 5 0 ) ( fs_erofs ) `it keeps no times` )
    ( ck ! ( fsm_writable `/srv` ) `nor is it writable` )
    : i sd ( fsm_open `/srv` 0 )
    ( ck >= sd 0 `opened to read, it is a directory handle` )
    : ~ b saw_data F
    ~ > ( fsm_readdir sd nm ) 0 { ? != 0 ( nurl_str_eq ( string_data nm ) `data` ) { = saw_data T } {} }
    : i _sdc ( fsm_close sd )
    ( ck saw_data `listing the mount point below it` )
    ( ckn ( fsm_unmount_all ) 0 `unmounted` )
    ( ckn ( fsm_fstab `bd0:/:ext4` ) 1 `the root volume alone again` )
    ( ckn ( fsm_stat `/srv` ) 1 `the hidden file is still a file` )
    ( ckn ( fsm_stat_field ( fsm_st_size ) ) 6 `with its bytes` )
    ( ckn ( fsm_unmount_all ) 0 `unmounted` )
    // A REAL directory of a FAT volume above a mount point stays the
    // volume's: writable, and its times FAT's business (EOPNOTSUPP).
    : String pc ( img rd `fat` )
    : i dc ( blkfile_create ( string_data pc ) 32768 )
    ( ckn dc 2 `bd2 is device 2` )
    ( ckn ( fsm_fstab `bd2:/:vfat` ) 1 `a blank FAT volume at /` )
    ( ckn ( fsm_mkdir `/srv` ) 0 `a real FAT directory /srv` )
    ( ckn ( fsm_unmount_all ) 0 `unmounted` )
    ( ckn ( fsm_fstab `bd2:/:vfat bd1:/srv/data:ext4` ) 2 `and a volume at /srv/data` )
    ( ck ( fsm_writable `/srv` ) `the FAT directory is writable` )
    ( ckn ( fsm_utime `/srv` 5 0 ) ( fs_eopnotsupp ) `its times are FAT's to refuse` )
    ( ckn ( fsm_unmount_all ) 0 `unmounted` )
    ( ckn ( fsm_fstab `bd0:/a:ext4 bd0:/b:ext4` ) ( fs_ebusy ) `one device twice is EBUSY` )
    ( nurl_print ( fsm_why ) ) ( nurl_print `\n` )
    ( ckn ( fsm_unmount_all ) 0 `and the first is unmounted` )
    // Refusals, each with its reason.
    ( ckn ( fsm_fstab `bd0:www:ext4` ) ( fs_einval ) `a relative mount point` )
    ( nurl_print ( fsm_why ) ) ( nurl_print `\n` )
    ( ckn ( fsm_fstab `sda:/www:ext4` ) ( fs_einval ) `a device that is not bdN` )
    ( nurl_print ( fsm_why ) ) ( nurl_print `\n` )
    ( ckn ( fsm_fstab `bd0:/www:btrfs` ) ( fs_eopnotsupp ) `an unknown filesystem` )
    ( nurl_print ( fsm_why ) ) ( nurl_print `\n` )
    ( ckn ( fsm_fstab `bd7:/www:ext4` ) ( fs_enodev ) `a device that is not there` )
    ( nurl_print ( fsm_why ) ) ( nurl_print `\n` )
    ( ckn ( fsm_fstab `bd0:/www:ext4:zz` ) ( fs_einval ) `flags that are not a number` )
    ( nurl_print ( fsm_why ) ) ( nurl_print `\n` )
    ( blkfile_close da )
    ( blkfile_close db )
    // The images go with the run.
    : b _r ?? ( dir_remove_all ( string_data rd ) ) { T _ → T F _ → F }
    ^ ? == g_failed 0 0 1
}
