$ `stdlib/fs/ext4core.nu`
$ `stdlib/fs/ext4dir.nu`

@ e4fs_create_in * Ext4Vol v i parent ( Vec u ) leaf i kind i perm → i { ^ ( fs_erofs ) }

@ e4fs_truncate_ino * Ext4Vol v i ino i len → i { ^ ( fs_erofs ) }
