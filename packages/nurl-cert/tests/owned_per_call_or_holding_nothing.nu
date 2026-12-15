// read_file_bytes answers per call (`retdyn`): a fresh Vec it hands over (`retost`), or an error literal that holds nothing and lends no parameter. Its result is the owned one it is on the other calls: a stub that owns its result, and its callers translate (AGORA-1284).
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`

@ main → i {
    ?? ( read_file_bytes `/etc/hostname` ) {
        T b → { ^ ( vec_len [u] b ) }
        F e → { ^ 0 }
    }
}
