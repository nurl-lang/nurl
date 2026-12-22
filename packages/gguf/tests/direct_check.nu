// direct_check.nu — a tensor's file, read past the page cache.
//
//   direct_check FILE [OTHER]
//
// Every tensor of FILE (all parts of a split model): the bytes a direct
// read of gguf_tensor_direct's file gets at gguf_tensor_pos are the bytes
// the mapping shows. With OTHER, that file is then moved to FILE's place
// while FILE is still mapped: the path now names other bytes, and no handle
// may be given for it.
//
//   direct_check --parts DIR
//
// writes the two files of a split model there: m-0000k-of-00002.gguf, each
// with two tensors.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/pfile.nu`
$ `stdlib/ext/env.nu`
$ `src/gguf.nu`
$ `src/write.nu`

// The first byte of `v` that starts a page.
unsafe @ page_start ( Vec u ) v → i {
    : i a # i ( vec_data [u] v )
    ^ % - PFILE_DIRECT_ALIGN % a PFILE_DIRECT_ALIGN PFILE_DIRECT_ALIGN
}

@ same_bytes Gguf g GgufTensor t PFile f → b {
    : i pg PFILE_DIRECT_ALIGN
    : i pos ( gguf_tensor_pos g t )
    : i lo * / pos pg pg
    : i want - + pos . t nbytes lo
    : i len * / + want - pg 1 pg pg
    : ( Vec u ) buf ( vec_zeroed [u] + len pg )
    : i at ( page_start buf )
    : i got ?? ( pfile_read_at f ( slice_window [u] ( slice_from_vec [u] buf ) at len ) lo ) { T n → n F _ → -1 }
    ? < got want { ^ F } {}
    : ( Slice u ) m ( gguf_tensor_bytes g t )
    : ~ i k 0
    ~ < k . t nbytes {
        ? != ( slice_at [u] m k ) ( vec_at [u] buf + + at - pos lo k ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

@ write_part s dir i no → b {
    : GgufW w ?? ( gw_new 32 ) { T w2 → w2 F _ → { ^ F } }
    ( gw_kv_str w `general.architecture` `selftest` )
    ( gw_kv_u32 w `split.no` no )
    ( gw_kv_u32 w `split.count` 2 )
    ( gw_kv_i32 w `split.tensors.count` 4 )
    : ~ i q 0
    ~ < q 2 {
        : i n * 1000 + 1 + q * 2 no
        : ( Vec u ) b ( vec_new [u] )
        : ~ i k 0
        ~ < k * 4 n { ( vec_push [u] b # u & + * k 7 n 255 ) = k + k 1 }
        : String nm ( string_from `t` )
        ( string_push_int nm + q * 2 no )
        ?? ( gw_tensor w ( string_data nm ) 0 1 n 1 1 1 b ) { T _ → {} F _ → { ^ F } }
        = q + q 1
    }
    : String path ( string_from dir )
    ( string_push_str path ? == no 0 `/m-00001-of-00002.gguf` `/m-00002-of-00002.gguf` )
    ?? ( gw_write w ( string_data path ) ) { T _ → { ^ T } F _ → { ^ F } }
}

@ main → i {
    : ( Vec String ) av ( env_args_list )
    ? & == ( vec_len [String] av ) 3 != 0 ( nurl_str_eq ( string_data ( vec_at [String] av 1 ) ) `--parts` ) {
        : s dir ( string_data ( vec_at [String] av 2 ) )
        ^ ? & ( write_part dir 0 ) ( write_part dir 1 ) 0 1
    } {}
    ? < ( vec_len [String] av ) 2 { ( nurl_eprint `usage: direct_check FILE [OTHER]\n` ) ^ 2 } {}
    : s path ( string_data ( vec_at [String] av 1 ) )
    : Gguf g ?? ( gguf_open path ) { T x → x F e → { ( nurl_eprint ( string_data e ) ) ^ 1 } }
    : ~ i bad 0
    : ~ i j 0
    ~ < j ( gguf_n_tensors g ) {
        ?? ( gguf_tensor_at g j ) {
            T t → {
                ?? ( gguf_tensor_direct g t ) {
                    T f → { ? ( same_bytes g t f ) {} { = bad + bad 1 } }
                    F → { = bad + bad 1 }
                }
            }
            F → { = bad + bad 1 }
        }
        = j + j 1
    }
    ( nurl_print `direct: ` )
    ( nurl_print ( nurl_str_int j ) )
    ( nurl_print ` tensors, ` )
    ( nurl_print ( nurl_str_int bad ) )
    ( nurl_print ` wrong\n` )
    ? > ( vec_len [String] av ) 2 {
        ?? ( fs_rename ( string_data ( vec_at [String] av 2 ) ) path ) { T _ → {} F _ → { ^ 1 } }
        ?? ( gguf_tensor_at g 0 ) {
            T t → {
                : b given ?? ( gguf_tensor_direct g t ) { T _ → T F → F }
                ( nurl_print ? given `replaced: a handle for the wrong file\n` `replaced: refused\n` )
            }
            F → {}
        }
    } {}
    ^ ? > bad 0 1 0
}
