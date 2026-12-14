// unikernel/demos/volumes.nu — two ext4 volumes, mounted where the
// command line's `vfs.fstab` says, as Unikraft Cloud states them:
//
//   vfs.fstab="bd0:/www:ext4:1:discard:mkmp bd1:/data:ext4:0:discard:mkmp"
//
// `/www` (flags 1: read-only) holds files the host put there (mkfs.ext4
// -d); `/data` starts
// blank and the guest formats it on the first boot. Nothing below is
// volume-aware: `read_file`, `write_file`, `dir_list`, `fs_stat` are the
// calls a hosted program makes. Run by unikernel/tests/ext4_gate.sh,
// three boots against the same two images.
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`

@ say s m → v { ( nurl_print m ) ( nurl_print `\n` ) }

@ yes s what b ok → v {
    ( nurl_print what )
    ( nurl_print ? ok `: yes\n` `: no\n` )
}

@ boots → i {
    ? ! ( file_exists `/data/boots.txt` ) { ^ 0 } {}
    ?? ( read_file `/data/boots.txt` ) {
        T txt → { ^ ?? ( string_to_int txt ) { T v → v F _ → 0 } }
        F _ → 0
    }
}

@ main → i {
    // The image's own root, the two mount points in it.
    : ( Vec String ) top ?? ( dir_list `/` ) { T v → v F _ → ( vec_new [String] ) }
    : ~ i k 0
    ~ < k ( vec_len [String] top ) {
        ( nurl_print `root: ` ) ( say ( string_data ( vec_at [String] top k ) ) )
        = k + k 1
    }
    // A file the host wrote, read through the volume.
    ?? ( read_file `/www/index.html` ) {
        T t → { ( nurl_print `www index: ` ) ( say ( string_data t ) ) }
        F _ → ( say `www index: missing` )
    }
    ?? ( fs_stat `/www/index.html` ) {
        T st → {
            ( nurl_print `www index mtime: ` ) ( nurl_println_int . st mtime )
            ( nurl_print `www index size: ` ) ( nurl_println_int . st size )
        }
        F _ → ( say `www index stat: no` )
    }
    ( yes `www sub file` ( file_exists `/www/assets/app.js` ) )
    ( yes `www is read-only` ! ?? ( write_file `/www/nope.txt` `x` ) { T _ → T F _ → F } )

    // The blank volume, formatted on the first boot, counting boots.
    : i n ( boots )
    ( nurl_print `boots_before=` ) ( nurl_println_int n )
    : String next ( string_new )
    ( string_push_int next + n 1 )
    ( yes `counter written` ?? ( write_file `/data/boots.txt` ( string_data next ) ) { T _ → T F _ → F } )
    ( yes `dir made` | ( file_exists `/data/logs` ) ?? ( dir_create `/data/logs` ) { T _ → T F _ → F } )
    : String big ( string_new )
    = k 0
    ~ < k 20000 { ( string_push_str big `0123456789` ) = k + k 1 }
    ( yes `big written` ?? ( write_file `/data/logs/big.txt` ( string_data big ) ) { T _ → T F _ → F } )
    ?? ( fs_stat `/data/logs/big.txt` ) {
        T st2 → { ( nurl_print `big size=` ) ( nurl_println_int . st2 size ) }
        F _ → ( say `big size=none` )
    }
    ( yes `renamed` ?? ( fs_rename `/data/logs/big.txt` `/data/big.txt` ) { T _ → T F _ → F } )
    : ( Vec String ) dl ?? ( dir_list `/data` ) { T v → v F _ → ( vec_new [String] ) }
    = k 0
    ~ < k ( vec_len [String] dl ) {
        ( nurl_print `data: ` ) ( say ( string_data ( vec_at [String] dl k ) ) )
        = k + k 1
    }
    ( yes `cross-volume rename refused` ! ?? ( fs_rename `/data/big.txt` `/www/big.txt` ) { T _ → T F _ → F } )
    ^ 0
}
