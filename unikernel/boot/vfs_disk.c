/*
 * NURL unikernel — unikernel/boot/vfs_disk.c
 *
 * Copyright (c) 2026 The NURL Project Developers
 * SPDX-License-Identifier: MIT OR Apache-2.0
 *
 * The volume half of the VFS: what `boot/vfs.c` asks only when the image
 * was built with a disk (`build_unikernel.sh --disk` links this file, and
 * nothing else does). vfs.c reaches each function through its weak
 * address, so an image without a disk carries none of this code.
 *
 * What lives here is what a VOLUME knows and the archive does not:
 *
 *   - which paths a volume owns ahead of the archive (a path under a
 *     mount point other than `/`: a mount hides what is beneath it);
 *   - a full `struct stat` — mode, inode, links, modification time to
 *     the nanosecond — for ext4 (FAT answers what it has);
 *   - lstat, which differs from stat only on a volume with symlinks;
 *   - utimensat, the modification time only (volumes are noatime).
 *
 * The answers come from the NURL side, `unikernel/fs/disk.nu` over
 * `stdlib/fs/fsmount.nu`: nurl_disk_stat looks a path up once and
 * nurl_disk_stat_field reads the fields of that one answer.
 */

typedef unsigned long vfs_size_t;

long long nurl_disk_ready(void);
long long nurl_disk_owns(const char *path);
long long nurl_disk_stat(const char *path);
long long nurl_disk_lstat(const char *path);
long long nurl_disk_fstat(long long h);
long long nurl_disk_stat_field(long long k);
long long nurl_disk_utime(const char *path, long long mtime, long long mtime_ns);
int       ifs_kind(const char *path, vfs_size_t *size_out);
int       ifs_exists(const char *path);
long long nurl_initfs_size(void);
void      vfs_fill_stat(void *st, int is_dir, long long size);
int       clock_gettime(int clk, void *tsp);

static void vd_put_u64(char *p, unsigned long long v) {
    int i;
    for (i = 0; i < 8; i++) p[i] = (char)((v >> (8 * i)) & 0xff);
}

static void vd_put_u32(char *p, unsigned int v) {
    int i;
    for (i = 0; i < 4; i++) p[i] = (char)((v >> (8 * i)) & 0xff);
}

int vfs_disk_owns(const char *path) {
    if (nurl_disk_ready() != 1) return 0;
    return nurl_disk_owns(path) == 1;
}

/* Fill `st` from the last nurl_disk_stat / nurl_disk_fstat answer, of
 * kind `kind` (1 file, 2 directory, 3 symlink). Offsets: see vfs.c's
 * stat(2) note. */
static void vd_fill(void *st, long long kind) {
    char *p = (char *)st;
    long long size = nurl_disk_stat_field(1);
    long long mt = nurl_disk_stat_field(2);
    long long ns = nurl_disk_stat_field(3);
    long long mode = nurl_disk_stat_field(4);
    long long ino = nurl_disk_stat_field(5);
    long long nlink = nurl_disk_stat_field(6);
    long long dev = nurl_disk_stat_field(7);
    vfs_fill_stat(st, kind == 2, kind == 2 ? 0 : size);
    if (kind == 3) vd_put_u64(p + 48, (unsigned long long)size);
    if (mode) vd_put_u32(p + 24, (unsigned int)mode);
    if (ino) vd_put_u64(p + 8, (unsigned long long)ino);
    vd_put_u64(p + 16, (unsigned long long)nlink);   /* 0 is real: unlinked, still open */
    if (dev) vd_put_u64(p, (unsigned long long)dev);       /* st_dev: one per volume */
    vd_put_u64(p + 72, (unsigned long long)mt);    /* atime: noatime, the mtime */
    vd_put_u64(p + 80, (unsigned long long)ns);
    vd_put_u64(p + 88, (unsigned long long)mt);    /* mtime */
    vd_put_u64(p + 96, (unsigned long long)ns);
    {
        long long ct = nurl_disk_stat_field(8);     /* ctime: its own, when the volume has one */
        vd_put_u64(p + 104, (unsigned long long)(ct ? ct : mt));
        vd_put_u64(p + 112, (unsigned long long)(ct ? 0 : ns));
    }
}

/* stat/lstat of a resolved path. `owned_only`: answer only for a path a
 * volume owns ahead of the archive. Returns 0 (filled), -errno, or 1 for
 * "not this layer's": the caller asks on. */
long vfs_disk_stat(const char *path, void *st, int follow, int owned_only) {
    long long k;
    if (nurl_disk_ready() != 1) return 1;
    if (owned_only && nurl_disk_owns(path) != 1) return 1;
    k = follow ? nurl_disk_stat(path) : nurl_disk_lstat(path);
    if (k < 0) return (long)k;
    if (k == 0) return owned_only ? -2 /* ENOENT */ : 1;
    vd_fill(st, k);
    return 0;
}

long vfs_disk_fstat(long long h, void *st) {
    long long k = nurl_disk_fstat(h);
    if (k < 0) return (long)k;
    vd_fill(st, k ? k : 1);
    return 0;
}

/* utimensat(2) on a resolved path, the modification time only (a volume
 * keeps no access times: it is mounted noatime). `times` NULL or
 * UTIME_NOW is now; UTIME_OMIT leaves the time alone. The image's
 * archive is read-only. */
#define VD_UTIME_NOW  ((1L << 30) - 1)
#define VD_UTIME_OMIT ((1L << 30) - 2)

/* Does the image's archive answer for `path`, by the same rule path stat
 * uses: an EMPTY archive's root is not a directory of its own (it must
 * not shadow a disk's `/`). */
static int vd_in_archive(const char *path) {
    int k = ifs_kind(path, 0);
    if (k == 2 && nurl_initfs_size() == 0) return 0;
    return k != 0;
}

long vfs_disk_utimensat(const char *path, const long long *times) {
    long long sec, ns, k;
    if (nurl_disk_ready() != 1) return vd_in_archive(path) ? -30 /* EROFS */ : -2;
    if (nurl_disk_owns(path) != 1 && vd_in_archive(path)) return -30;
    if (times && times[3] == VD_UTIME_OMIT) {
        /* Nothing to change — but only for something that is there. */
        k = nurl_disk_stat(path);
        if (k < 0) return (long)k;
        return k == 0 ? -2 /* ENOENT */ : 0;
    }
    if (!times || times[3] == VD_UTIME_NOW) {
        long long ts[2];
        clock_gettime(0, ts);
        sec = ts[0]; ns = ts[1];
    } else {
        sec = times[2]; ns = times[3];
    }
    return (long)nurl_disk_utime(path, sec, ns);
}
