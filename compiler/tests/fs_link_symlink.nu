// A hard link to a symlink is another name of the symlink, and none of the file it leads
// to: `d/again` leads to `file`, and `file` has one name. (AGORA-2216. A file system may
// refuse a symlink a second name; then there is none.)
$ `stdlib/std/fs.nu`

@ names s path → i { ^ ?? ( fs_lstat path ) { T st → . st nlink F _ → 0 } }

@ is_link s path → b { ^ ?? ( fs_lstat path ) { T st → ( stat_is_symlink st ) F _ → F } }

@ main → i {
    ?? ( write_file `file` `text` ) { T _ → {} F _ → { ( nurl_println `no file` ) ^ 1 } }
    ?? ( fs_symlink `file` `one` ) { T _ → {} F _ → { ( nurl_println `no symlink` ) ^ 1 } }
    : b made ?? ( fs_link `one` `again` ) { T _ → T F _ → F }
    ( nurl_println ? | ! made ( is_link `again` ) `a name of the symlink, or none` `a name of the file` )
    ( nurl_println ? == 1 ( names `file` ) `the file has one name` `the file has another name` )
    ^ 0
}
