// stdlib/fs/fserr.nu — the error numbers a filesystem in this stdlib
// answers with: negative Linux errno values, because the guest's VFS
// (`unikernel/boot/vfs.c`) turns them straight into `errno` and a
// translation table is one more thing to get wrong.
//
// Shared by the ext4 layers; FAT keeps its own `fe_*` spellings of the
// same numbers (stdlib/fs/fatfs.nu).

@ fs_eperm → i { ^ - 0 1 }

@ fs_enoent → i { ^ - 0 2 }

@ fs_eio → i { ^ - 0 5 }

@ fs_ebadf → i { ^ - 0 9 }

@ fs_enomem → i { ^ - 0 12 }

@ fs_ebusy → i { ^ - 0 16 }

@ fs_eexist → i { ^ - 0 17 }

@ fs_exdev → i { ^ - 0 18 }

@ fs_enodev → i { ^ - 0 19 }

@ fs_enotdir → i { ^ - 0 20 }

@ fs_eisdir → i { ^ - 0 21 }

@ fs_einval → i { ^ - 0 22 }

@ fs_emfile → i { ^ - 0 24 }

@ fs_efbig → i { ^ - 0 27 }

@ fs_enospc → i { ^ - 0 28 }

@ fs_erofs → i { ^ - 0 30 }

@ fs_emlink → i { ^ - 0 31 }

@ fs_enametoolong → i { ^ - 0 36 }

@ fs_enotempty → i { ^ - 0 39 }

@ fs_eloop → i { ^ - 0 40 }

// The volume's own structures are inconsistent: a checksum that does not
// match, a pointer outside the volume, a directory record that runs off
// its block. Linux spells it EUCLEAN ("structure needs cleaning").
@ fs_ecorrupt → i { ^ - 0 117 }

@ fs_eopnotsupp → i { ^ - 0 95 }
