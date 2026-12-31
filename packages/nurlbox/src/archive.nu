// nurlbox/archive.nu — tar, gzip, gunzip and zcat.
//
// The codecs are the stdlib's own (`stdlib/ext/tar.nu`, `stdlib/ext/compress.nu`);
// this file is the command line, the naming rules (`x.gz` ⇄ `x`), the archive
// walk and what a member becomes on disk. Everything goes by in pieces: an
// archive never has to fit in memory.

$ `stdlib/core/io.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/std/process.nu`
$ `stdlib/std/sort.nu`
$ `stdlib/std/cmp.nu`
$ `stdlib/std/hash.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/time.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/ext/tar.nu`
$ `stdlib/ext/compress.nu`
$ `bx.nu`

// ── Where bytes go ────────────────────────────────────────────────

// Standard output or a file, through gzip or as they are.
: BxSink {
    File file  // the null File: standard output
    b packed
    Gzip gz
    String name
    b nowhere  // for `gzip -t`: what comes is not kept
    b ok
}

@ __sink sink File file b packed i level s name → BxSink { ^ @ BxSink { file packed ( gzip_init level ) ( string_from name ) F T } }

// What is ready goes out; a failure is reported once.
@ __sink_raw inout BxSink k ( Vec u ) bytes → v {
    ? | ! . k ok . k nowhere { ^ } {}
    ? ! ( file_is_open . k file ) { ( bx_write_bytes bytes ) ^ } {}
    ?? ( file_write_chunk . k file bytes ) {
        T _ → {}
        F e → {
            ( bx_err_at ( string_data . k name ) ( bx_ioerr e ) )
            = . k ok F
        }
    }
}

@ __sink_put inout BxSink k ( Vec u ) bytes → v {
    ? ! . k packed { ( __sink_raw k bytes ) ^ } {}
    : ( Vec u ) out ( vec_new [u] )
    ( gzip_update . k gz bytes out )
    ( __sink_raw k out )
}

@ __sink_zeros inout BxSink k i n → v {
    : ~ i left n
    ~ & > left 0 . k ok {
        : i some ? < left BX_PIECE left BX_PIECE
        ( __sink_put k ( vec_zeroed [u] some ) )
        = left - left some
    }
}

@ __sink_end inout BxSink k → v {
    ? . k packed {
        : ( Vec u ) out ( vec_new [u] )
        ( gzip_final . k gz out )
        ( __sink_raw k out )
    } {}
    ?? ( file_close . k file ) {
        T _ → {}
        F e → {
            ? . k ok { ( bx_err_at ( string_data . k name ) ( bx_ioerr e ) ) } {}
            = . k ok F
        }
    }
}

// ── gzip / gunzip / zcat ──────────────────────────────────────────

// `x.gz` → `x`, `x.tgz` → `x.tar`; nothing for a name that has no such end.
@ __gz_strip s path → ?String {
    : i n ( nurl_str_len path )
    ? & > n 3 != 0 ( nurl_str_ends path `.gz` ) { ^ @ ?String { T ( string_from ( nurl_str_slice path 0 - n 3 ) ) } } {}
    ? & > n 4 != 0 ( nurl_str_ends path `.tgz` ) {
        : String out ( string_from ( nurl_str_slice path 0 - n 4 ) )
        ( string_push_str out `.tar` )
        ^ @ ?String { T out }
    } {}
    ? & > n 2 != 0 ( nurl_str_ends path `.z` ) { ^ @ ?String { T ( string_from ( nurl_str_slice path 0 - n 2 ) ) } } {}
    ^ @ ?String { F # String 0 }
}

// So much of a gzip stream is unpacked at a time: a byte of it can stand for
// 1,032.
: i GZ_PART 4096

// All of `src` through gzip, or back (`k` is `packed` then not), to `k`.
@ __gz_pump inout BxSource src b decompress inout BxSink k s name → b {
    : ~ b ok T
    : ~ Gunzip z ( gunzip_init 0 )
    : ~ b more T
    : ( Vec u ) out ( vec_new [u] )
    ~ & more & ok . k ok {
        : ( Vec u ) piece ( bx_next src BX_PIECE ok )
        = more > ( vec_len [u] piece ) 0
        ? ! ok { break } {}
        ? decompress {
            : ~ i at 0
            ~ T {
                ( vec_clear [u] out )
                : ( Vec u ) part ( __gz_part piece at )
                = at + at ( vec_len [u] part )
                : !v CompressErr r ? more ( gunzip_update z part out ) ( gunzip_final z out )
                ( __sink_put k out )
                ?? r {
                    T _ → {}
                    F e → {
                        ( flush )
                        ( bx_err_at name ( compress_err_name e ) )
                        = ok F
                    }
                }
                ? | | ! ok ! . k ok >= at ( vec_len [u] piece ) { break } {}
            }
        } { ( __sink_put k piece ) }
    }
    ( __sink_end k )
    ^ & ok . k ok
}

@ __gz_part ( Vec u ) piece i at → ( Vec u ) {
    : i left - ( vec_len [u] piece ) at
    ^ ( slice_to_vec [u] ( slice_window [u] ( slice_from_vec [u] piece ) at ? < left GZ_PART left GZ_PART ) )
}

@ ap_gzip ( Vec String ) argv → i {
    : String me_s ( bx_name )
    : s me ( string_data me_s )
    : BxOpts o ( bx_getopt argv 1 `cdfktnq123456789` `stdout=c,decompress=d,force=f,keep=k,test=t,quiet=q` )
    ? ! ( bx_ok o ) { ^ 1 } {}
    : b test ( bx_has o `t` )
    : b decompress | test | ( bx_has o `d` ) | ( bx_streq me `gunzip` ) ( bx_streq me `zcat` )
    : b to_stdout | ( bx_has o `c` ) ( bx_streq me `zcat` )
    : ~ i level 6
    : ~ i l 1
    ~ < l 10 {
        ? ( bx_has o ( nurl_str_int l ) ) { = level l } {}
        = l + l 1
    }
    : ( Vec String ) ins ( vec_new [String] )
    ( bx_inputs o ins )
    : ~ i rc 0
    : ~ i i 0
    ~ < i ( vec_len [String] ins ) {
        : s p ( bx_at ins i )
        ? | | test to_stdout ( bx_is_stdin p ) {
            : ~ BxSink k ( __sink ( file_none ) ! decompress level `standard output` )
            = . k nowhere test
            : ~ BxSource src ( bx_source p )
            ? ! ( __gz_pump src decompress k p ) { = rc 1 } {}
        } { ? ! ( __gz_file p decompress level ( bx_has o `k` ) ( bx_has o `f` ) ) { = rc 1 } {} }
        = i + i 1
    }
    ^ rc
}

// `p` in a file beside it, with its mode and time, and then `p` goes unless
// `keep`: that is what makes `gzip x` leave only `x.gz`. Nothing that is there is
// written over (without `force`), and what is not whole does not stay: it is
// written under another name, and takes its own when it is. (So with `force`,
// too, for a name that is one more of `p` itself.)
@ __gz_file s p b decompress i level b keep b force → b {
    : ~ String target ( string_from p )
    ? decompress {
        ?? ( __gz_strip p ) {
            T name → { = target name }
            F _ → {
                ( bx_err_at p `unknown suffix - ignored` )
                ^ F
            }
        }
    } { ( string_push_str target `.gz` ) }
    : FileStat st ?? ( fs_stat p ) {
        T x → x
        F e → {
            ( bx_err_at p ( bx_ioerr e ) )
            ^ F
        }
    }
    ? ! ( stat_is_file st ) {
        ( bx_err_at p `not a file` )
        ^ F
    } {}
    : s to ( string_data target )
    ? & ! force ?? ( fs_lstat to ) { T _ → T F _ → F } {
        ( bx_err_at to ( bx_ioerr @ IoErr { AlreadyExists } ) )
        ^ F
    } {}
    : String beside ?? ( fs_tempfile ( string_data ( path_dirname to ) ) `.gz-` ) {
        T name → name
        F e → {
            ( bx_err_at to ( bx_ioerr e ) )
            ^ F
        }
    }
    : s tmp ( string_data beside )
    : b whole ?? ( file_create tmp ) {
        T f → {
            : ~ BxSink k ( __sink f ! decompress level to )
            : ~ BxSource src ( bx_source p )
            ( __gz_pump src decompress k p )
        }
        F e → {
            ( bx_err_at to ( bx_ioerr e ) )
            F
        }
    }
    ? whole {
        // (Not setuid and its like: the new file is of who runs this.)
        ( bx_rights p tmp & ( stat_mode_bits st ) 511 )
        ?? ( fs_set_times tmp . st atime . st atime_ns . st mtime . st mtime_ns T ) { T _ → {} F _ → {} }
    } {}
    : b placed && whole ?? ( fs_rename tmp to ) { T _ → T F e → { ( bx_err_at to ( bx_ioerr e ) ) F } }
    ? ! placed {
        ?? ( file_delete tmp ) { T _ → {} F _ → {} }
        ^ F
    } {}
    ? ! keep { ?? ( file_delete p ) { T _ → {} F e → { ( bx_err_at p ( bx_ioerr e ) ) ^ F } } } {}
    ^ T
}

// ── tar: writing ──────────────────────────────────────────────────

: TarOut {
    BxSink out
    b verbose
    b names_apart  // the archive goes to standard output: the names to the other one
    i dev  // the archive's own file, which is no member of it
    i ino
    ( HashMap String String ) first  // of a file with more than one name (`device:inode`), the one it was written under
    i uid  // the last file's owner and group, and what they are called
    i gid
    String user
    String group
    b slash_said
    b ok
}

@ __tar_say inout TarOut w s name → v {
    ? ! . w verbose { ^ } {}
    ? . w names_apart { ( nurl_eprint name ) ( nurl_eprint `\n` ) } { ( nurl_print name ) ( nurl_print `\n` ) }
}

@ __tar_failed inout TarOut w s path IoErr e → v {
    ( bx_err_at path ( bx_ioerr e ) )
    = . w ok F
}

// The name `path` has in an archive: a relative one, that goes on from the last `..`
// in it.
@ __tar_named s path inout b said → String {
    : i n ( nurl_str_len path )
    : ~ i from 0
    : ~ i start 0
    : ~ i k 0
    ~ <= k n {
        ? | == k n == 47 ( nurl_str_get path k ) {
            ? && == - k start 2 && == 46 ( nurl_str_get path start ) == 46 ( nurl_str_get path + start 1 ) { = from ? < k n + k 1 k } {}
            = start + k 1
        } {}
        = k + k 1
    }
    ? > from 0 {
        ? ! said { ( bx_err `removing leading '../' from member names` ) = said T } {}
        ^ ( __tar_inside ( nurl_str_slice path from - n from ) said )
    } {}
    ^ ( __tar_inside path said )
}

// `path` without what makes it start at the root.
@ __tar_inside s path inout b said → String {
    : i n ( nurl_str_len path )
    : ~ i from 0
    ~ & < from n == 47 ( nurl_str_get path from ) { = from + from 1 }
    ? & > from 0 ! said {
        ( bx_err `removing leading '/' from member names` )
        = said T
    } {}
    ^ ( string_from ( nurl_str_slice path from - n from ) )
}

// `path` and, for a directory, everything under it, in the order of its names.
@ __tar_add inout TarOut w s path → v {
    ?? ( fs_lstat path ) {
        F e → { ( __tar_failed w path e ) }
        T st → {
            : ~ b said . w slash_said
            : ~ TarHead h ( tar_head ( string_data ( __tar_named path said ) ) 48 )
            = . w slash_said said
            = . h mode ( stat_mode_bits st )
            = . h mtime . st mtime
            = . h uid . st uid
            = . h gid . st gid
            ? != . st uid . w uid {
                = . w uid . st uid
                = . w user ?? ( fs_user_name . st uid ) { T u → u F _ → ( string_new ) }
            } {}
            ? != . st gid . w gid {
                = . w gid . st gid
                = . w group ?? ( fs_group_name . st gid ) { T g → g F _ → ( string_new ) }
            } {}
            = . h user ( string_clone . w user )
            = . h group ( string_clone . w group )
            ? ( stat_is_dir st ) {
                = . h typeflag 53
                ? & > ( string_len . h path ) 0 == 0 ( nurl_str_ends ( string_data . h path ) `/` ) { ( string_push_char . h path 47 ) } {}
                // (The root of the file system has no name.)
                ? > ( string_len . h path ) 0 { ( __tar_member w h ) } {}
                ?? ( dir_list path ) {
                    F e → { ( __tar_failed w path e ) }
                    T names → {
                        ( sort_by [String] names \ String a String b → i { ^ ( cmp_string a b ) } )
                        : ~ i k 0
                        ~ & < k ( vec_len [String] names ) . . w out ok {
                            : String sub ( path_join path ( bx_at names k ) )
                            ( __tar_add w ( string_data sub ) )
                            = k + k 1
                        }
                    }
                }
                ^
            } {}
            ? & == . st dev . w dev == . st ino . w ino {
                ( bx_err_at path `file is the archive; not put into itself` )
                ^
            } {}
            // A second name of a file that is in the archive is a link to the first.
            : String id ( string_new )
            ? > . st nlink 1 {
                ( string_push_int id . st dev )
                ( string_push_char id 58 )
                ( string_push_int id . st ino )
                ?? ( map_get [String String] . w first id \ String k → i { ^ ( hash_string ( string_data k ) ) } \ String a String b → b { ^ ( string_eq a b ) } ) {
                    T name → {
                        = . h typeflag 49
                        = . h link name
                        ( __tar_member w h )
                        ^
                    }
                    F _ → {}
                }
            } {}
            : String name ( string_clone . h path )
            ? ( stat_is_symlink st ) {
                ?? ( fs_readlink path ) {
                    T target → {
                        = . h typeflag 50
                        = . h link target
                        ( __tar_member w h )
                        ( __tar_first w id name )
                    }
                    F e → { ( __tar_failed w path e ) }
                }
                ^
            } {}
            ? ( stat_is_file st ) {
                = . h size . st size
                ? ( __tar_file w h path ) { ( __tar_first w id name ) } {}
                ^
            } {}
            // (A device's numbers are not kept: only a FIFO is whole without.)
            ? == ( stat_kind st ) FS_KIND_FIFO {
                = . h typeflag 54
                ( __tar_member w h )
                ( __tar_first w id name )
                ^
            } {}
            ( bx_err_at path `neither a file, a directory, a link nor a FIFO; left out` )
            = . w ok F
        }
    }
}

// The file `id`, one with more names, is in the archive as `name`.
@ __tar_first inout TarOut w String id String name → v {
    ? == ( string_len id ) 0 { ^ } {}
    : ?String _before ( map_set [String String] . w first ( string_clone id ) ( string_clone name ) \ String k → i { ^ ( hash_string ( string_data k ) ) } \ String a String b → b { ^ ( string_eq a b ) } )
}

@ __tar_member inout TarOut w TarHead h → v {
    ( __tar_say w ( string_data . h path ) )
    ( __sink_put . w out ( tar_head_bytes h ) )
}

@ __tar_file inout TarOut w TarHead h s path → b {
    // Opened before its header is written: a file that cannot be read is no
    // member.
    : File f ?? ( file_open path ) {
        T x → x
        F e → { ( __tar_failed w path e ) ^ F }
    }
    ( __tar_member w h )
    // The header has said how many bytes come: a file that grows is cut there,
    // one that shrinks is filled up.
    : ~ i left . h size
    : ~ b whole T
    ~ & > left 0 . . w out ok {
        ?? ( file_read_chunk f ? < left BX_PIECE left BX_PIECE ) {
            T piece → {
                ? == ( vec_len [u] piece ) 0 {
                    ( bx_err_at path `file shrank; filled up with zeros` )
                    = . w ok F
                    = whole F
                    ( __sink_zeros . w out left )
                    = left 0
                } {
                    ( __sink_put . w out piece )
                    = left - left ( vec_len [u] piece )
                }
            }
            F e → {
                ( __tar_failed w path e )
                = whole F
                ( __sink_zeros . w out left )
                = left 0
            }
        }
    }
    ( __sink_put . w out ( vec_zeroed [u] ( tar_padding . h size ) ) )
    ^ whole
}

// ── tar: reading ──────────────────────────────────────────────────

// An archive as it comes, through gunzip if it is one of those.
: TarIn {
    BxSource src
    b packed
    Gunzip z
    ( Vec u ) piece  // of a packed one: what is read, unpacked up to `unpacked`
    i unpacked
    ( Vec u ) buf  // bytes of the archive, not used yet from `at` on
    i at
    TarScan scan
    b more
    b ok
    String name
}

// The next piece, unpacked, on the end of `buf`. F at the end.
@ __tar_fetch inout TarIn a → b {
    ? | ! . a more ! . a ok { ^ F } {}
    ( bytes_drop_front . a buf . a at )
    = . a at 0
    ? >= . a unpacked ( vec_len [u] . a piece ) {
        : ~ b ok T
        = . a piece ( bx_next . a src BX_PIECE ok )
        = . a unpacked 0
        ? ! ok { = . a ok F ^ F } {}
        = . a more > ( vec_len [u] . a piece ) 0
    } {}
    ? ! . a packed {
        ( bytes_extend_bytes . a buf . a piece )
        = . a unpacked ( vec_len [u] . a piece )
        ^ . a more
    } {}
    ? ! . a more { ( __tar_unpacked a ( gunzip_final . a z . a buf ) ) ^ . a ok } {}
    : ( Vec u ) part ( __gz_part . a piece . a unpacked )
    = . a unpacked + . a unpacked ( vec_len [u] part )
    ( __tar_unpacked a ( gunzip_update . a z part . a buf ) )
    ^ . a ok
}

@ __tar_unpacked inout TarIn a ! v CompressErr r → v {
    ?? r {
        T _ → {}
        F e → {
            ( bx_err_at ( string_data . a name ) ( compress_err_name e ) )
            = . a ok F
        }
    }
}

// Behind the last member of a packed archive: the stream is read to its end,
// which is where its checksum and its length are.
@ __tar_drain inout TarIn a → v {
    ? ! . a packed { ^ } {}
    ~ ( __tar_fetch a ) { = . a at ( vec_len [u] . a buf ) }
}

// Whether `n` bytes are there.
@ __tar_ready inout TarIn a i n → b {
    ~ < - ( vec_len [u] . a buf ) . a at n { ? ! ( __tar_fetch a ) { ^ >= - ( vec_len [u] . a buf ) . a at n } {} }
    ^ T
}

// The next bytes, `most` at the most and one at least; none at the end.
@ __tar_take inout TarIn a i most → ( Vec u ) {
    ~ == ( vec_len [u] . a buf ) . a at { ? ! ( __tar_fetch a ) { ? == ( vec_len [u] . a buf ) . a at { ^ ( vec_new [u] ) } {} } {} }
    : i here - ( vec_len [u] . a buf ) . a at
    : i n ? < here most here most
    : ( Vec u ) out ( slice_to_vec [u] ( slice_window [u] ( slice_from_vec [u] . a buf ) . a at n ) )
    = . a at + . a at n
    ^ out
}

// Pass over `n` bytes; in a file that is not packed they are not read. F where
// the archive ends before them.
@ __tar_pass inout TarIn a i n → b {
    : ~ i left n
    ~ > left 0 {
        : i here - ( vec_len [u] . a buf ) . a at
        ? >= here left { = . a at + . a at left ^ T } {}
        = left - left here
        = . a at ( vec_len [u] . a buf )
        ? & ! . a packed > left BX_PIECE {
            : ~ b ok T
            : i passed ( bx_skip . a src left ok )
            ^ & ok == passed left
        } {}
        ? ! ( __tar_fetch a ) { ? == ( vec_len [u] . a buf ) . a at { ^ F } {} } {}
    }
    ^ T
}

@ __tar_open s file b gz → TarIn {
    : ~ TarIn a @ TarIn { ( bx_source file ) F ( gunzip_init 0 ) ( vec_new [u] ) 0 ( vec_new [u] ) 0 ( tar_scan ) T T ( string_from file ) }
    // A gzip member starts 1f 8b; `-z` is then a formality rather than a
    // requirement, which is what every modern tar does.
    ( __tar_ready a 2 )
    ? & & . a ok >= ( vec_len [u] . a buf ) 2 & == 31 # i ( vec_at [u] . a buf 0 ) == 139 # i ( vec_at [u] . a buf 1 ) {
        = . a packed T
        = . a piece ( vec_clone [u] . a buf )
        = . a unpacked 0
        ( vec_clear [u] . a buf )
    } {
        ? & gz . a ok {
            ( bx_err_at file `not in gzip format` )
            = . a ok F
        } {}
    }
    ^ a
}

// The next member's header; none at the end of the archive, or where it is not
// one, which is said and makes `a.ok` F.
@ __tar_next inout TarIn a → ?TarHead {
    ~ . a ok {
        ? ! ( __tar_ready a 512 ) {
            // (An archive may end without its zeros.)
            ? & . a ok > ( vec_len [u] . a buf ) . a at { ( __tar_bad a `short read` ) } {}
            ^ @ ?TarHead { F }
        } {}
        : ( Vec u ) block ( __tar_take a 512 )
        ?? ( tar_scan_block . a scan ( slice_from_vec [u] block ) ) {
            F e → { ( __tar_bad a ( tar_err_name e ) ) }
            T kind → {
                ?? kind {
                    TarEnd → { ^ @ ?TarHead { F } }
                    TarMember h → {
                        : ~ b map && == . h sparse T == # i ( vec_at [u] block 156 ) 83
                        = map && map ( tar_sparse_more ( slice_from_vec [u] block ) T )
                        ~ map {
                            : b there ( __tar_ready a 512 )
                            = map && there ( tar_sparse_more ( slice_from_vec [u] ( __tar_take a 512 ) ) F )
                            ? ! there { ( __tar_bad a `short read` ) } {}
                        }
                        ^ @ ?TarHead { T h }
                    }
                    TarMore n → {
                        ? ( __tar_ready a + n ( tar_padding n ) ) {
                            : ( Vec u ) data ( __tar_take a + n ( tar_padding n ) )
                            ( vec_truncate [u] data n )
                            ?? ( tar_scan_more . a scan data ) { T _ → {} F e → { ( __tar_bad a ( tar_err_name e ) ) } }
                        } { ( __tar_bad a `short read` ) }
                    }
                }
            }
        }
    }
    ^ @ ?TarHead { F }
}

@ __tar_bad inout TarIn a s why → v {
    ? . a ok { ( bx_err_at ( string_data . a name ) why ) } {}
    = . a ok F
}

// Whether the member is one of those asked for: itself, or something under it.
// `used` is marked for the one that asked.
@ __tar_wanted BxOpts o s name ( Vec i ) used → b {
    : i n ( bx_operand_count o )
    ? == n 0 { ^ T } {}
    : ~ i k 0
    ~ < k n {
        : s want ( bx_operand o k )
        : ~ i wn ( nurl_str_len want )
        ~ & > wn 1 == 47 ( nurl_str_get want - wn 1 ) { = wn - wn 1 }
        : ( Slice u ) whole ( slice_of_str name )
        : i nn ( slice_len [u] whole )
        ? && >= nn wn && || == nn wn == 47 ( slice_byte whole wn ) ( slice_bytes_eq ( slice_window [u] whole 0 wn ) ( slice_window [u] ( slice_of_str want ) 0 wn ) ) {
            ( vec_put [i] used k 1 )
            ^ T
        } {}
        = k + k 1
    }
    ^ F
}

// `-tv`: the member as `ls -l` has a file, its time and what a link points at.
@ __tar_line String out TarHead h b verbose → v {
    ? verbose {
        : i kind ?? . h typeflag { 53 → 16384 50 → 40960 51 → 8192 52 → 24576 54 → 4096 _ → 32768 }
        : FileStat st @ FileStat { | . h mode kind . h size . h mtime 0 0 0 1 0 0 0 0 0 0 0 0 0 }
        ( string_append out ( stat_mode_string st ) )
        ( string_push_char out 32 )
        ? > ( string_len . h user ) 0 { ( string_append out . h user ) } { ( string_push_int out . h uid ) }
        ( string_push_char out 47 )
        ? > ( string_len . h group ) 0 { ( string_append out . h group ) } { ( string_push_int out . h gid ) }
        ( string_push_char out 32 )
        ( bx_push_int out . h size 9 32 )
        ( string_push_char out 32 )
        ( string_append out ( time_format ( time_local . h mtime ) `%Y-%m-%d %H:%M:%S` ) )
        ( string_push_char out 32 )
    } {}
    ( string_append out . h path )
    ? & verbose | == . h typeflag 49 == . h typeflag 50 {
        ( string_push_str out ` -> ` )
        ( string_append out . h link )
    } {}
    ( string_push_char out 10 )
}

// A member is written where its name leads, through links, too, that the archive
// has made before: so none of those may lead out of the directory. A symlink whose
// target could, one from the root or with a `..` in it, is made at the end; until
// then an empty file stands in for it, which a later member can take the place of
// or link to, as it could with the link. (What GNU tar does.) Places are kept
// with every link in them resolved, so that no link made later changes them.
: TarWait {
    String at
    String target
    i mtime
    String id  // the empty file's (`device:inode`)
    i first  // which of the waiting ones the file was made for
}

// The modes and times of directories wait, too: a member put into one changes
// its time, and may not be allowed any more.
: TarDir {
    String at
    String id
    i depth
    i nr  // the last word on one that is there twice is the later member's
    TarHead h
}

: TarTo {
    s dest
    b keep  // -k: what is there stays
    b to_stdout
    b slash_said
    b ok
    ( Vec TarWait ) waits
    ( Vec i ) over  // of each: 1, its file is gone
    ( HashMap String i ) standing  // the files that stand in for one, by their id
    ( Vec TarDir ) dirs
    ( HashMap String i ) gone  // the directories that made room, by their id: which of `dirs` came before that. The next one made may get the number.
    i bits  // of a member's mode, those that it gets
}

// With -p, and for root, a member gets the mode that the archive has for it, else
// the permission bits that the umask leaves.
@ __tar_to BxOpts o → TarTo {
    : i mask ( bx_making 511 )
    ( bx_made mask )
    : i bits ? | ( bx_has o `p` ) == ( proc_self_euid ) 0 4095 & 511 ~ mask
    ^ @ TarTo { ? ( bx_has o `C` ) ( bx_val o `C` ) `.` ( bx_has o `k` ) ( bx_has o `O` ) F T ( vec_new [TarWait] ) ( vec_new [i] ) ( map_new [String i] ) ( vec_new [TarDir] ) ( map_new [String i] ) bits }
}

@ __tar_id FileStat st → String {
    : String id ( string_new )
    ( string_push_int id . st dev )
    ( string_push_char id 58 )
    ( string_push_int id . st ino )
    ^ id
}

@ __tar_oops inout TarTo w String path s why → v {
    ( bx_err_at ( string_data path ) why )
    = . w ok F
}

// Where the member `name` goes. (A slash at its end would ask for what a link
// there leads to.)
@ __tar_place TarTo w String name → String {
    : ~ i n ( string_len name )
    ~ & > n 1 == 47 ( nurl_str_get ( string_data name ) - n 1 ) { = n - n 1 }
    ^ ( path_join . w dest ( string_data ( string_substr name 0 n ) ) )
}

// `full` with the links in its directory's name resolved.
@ __tar_resolved String full → String {
    : String parent ( path_dirname ( string_data full ) )
    ^ ?? ( path_canonical ( path_new ( string_data parent ) ) ) {
        T p → ( path_join ( path_str p ) ( string_data ( path_basename ( string_data full ) ) ) )
        F _ → ( string_clone full )
    }
}

// The directory `full` is to be in, and nothing at `full` itself. F, and said,
// where that cannot be had; F alone when what is there is to stay.
@ __tar_room inout TarTo w String name String full → b {
    : String parent ( path_dirname ( string_data full ) )
    ?? ( dir_create_all ( string_data parent ) ) {
        T _ → {}
        F e → { ( __tar_oops w name ( bx_ioerr e ) ) ^ F }
    }
    ?? ( fs_lstat ( string_data full ) ) {
        F _ → { ^ T }
        T st → {
            ? . w keep { ^ F } {}
            ? ( stat_is_dir st ) {
                // (An empty one makes room.)
                ?? ( dir_remove ( string_data full ) ) { T _ → {
                        : ?i _before ( map_set [String i] . w gone ( __tar_id st ) ( vec_len [TarDir] . w dirs ) \ String k → i { ^ ( hash_string ( string_data k ) ) } \ String a String b → b { ^ ( string_eq a b ) } )
                        ^ T
                    } F _ → { ( __tar_oops w name `there is a directory of this name` ) ^ F } }
            } {}
            // (Not written into: it may have other names, or be a link to
            // somewhere else.)
            ?? ( file_delete ( string_data full ) ) { T _ → {} F e → { ( __tar_oops w name ( bx_ioerr e ) ) ^ F } }
            // With its last name an empty file is gone, and its number free for
            // the next one.
            ? == . st nlink 1 {
                ?? ( map_remove [String i] . w standing ( __tar_id st ) \ String k → i { ^ ( hash_string ( string_data k ) ) } \ String a String b → b { ^ ( string_eq a b ) } ) {
                    T k → { ( vec_put [i] . w over k 1 ) }
                    F _ → {}
                }
            } {}
            ^ T
        }
    }
}

// The bytes of `h`, to its file. What cannot be written is passed over, so that
// the next header is found.
@ __tar_unfile inout TarIn a inout TarTo w TarHead h → v {
    : String full ( __tar_place w . h path )
    : ~ File f ( file_none )
    : ~ b write F
    ? . w to_stdout {} {
        ? ( __tar_room w . h path full ) {
            // (Nobody else's to read before it has the mode that it is to have.)
            : i mask ( bx_making 384 )
            ?? ( file_create ( string_data full ) ) {
                T x → { = f x = write T }
                F e → { ( __tar_oops w . h path ( bx_ioerr e ) ) }
            }
            ( bx_made mask )
        } {}
    }
    : ~ i left . h size
    ~ & > left 0 | write . w to_stdout {
        : ( Vec u ) piece ( __tar_take a left )
        ? == ( vec_len [u] piece ) 0 { ( __tar_bad a `short read` ) ^ } {}
        = left - left ( vec_len [u] piece )
        ? . w to_stdout { ( bx_write_bytes piece ) } {
            ?? ( file_write_chunk f piece ) { T _ → {} F e → { ( __tar_oops w . h path ( bx_ioerr e ) ) = write F } }
        }
    }
    ? ! ( __tar_pass a + left ( tar_padding . h size ) ) { ( __tar_bad a `short read` ) } {}
    ? ! write { ^ } {}
    ?? ( file_close f ) { T _ → {} F e → { ( __tar_oops w . h path ( bx_ioerr e ) ) } }
    ( __tar_finish w h full )
}

// The mode and the time that the archive has for it. What is unpacked belongs to who
// unpacks it, so a setuid bit stays only where that is the owner that the archive
// names, and a setgid bit where it is the group: they lend what the owner may do.
@ __tar_finish inout TarTo w TarHead h String full → v {
    : i mode ?? ( fs_lstat ( string_data full ) ) { T now → ( bx_mode_for now . h uid . h gid . h mode ) F _ → & . h mode 1023 }
    ?? ( set_permissions ( string_data full ) & mode . w bits ) { T _ → {} F e → { ( __tar_oops w . h path ( bx_ioerr e ) ) } }
    ?? ( fs_set_times ( string_data full ) . h mtime 0 . h mtime 0 T ) { T _ → {} F e → { ( __tar_oops w . h path ( bx_ioerr e ) ) } }
}

@ __tar_extract inout TarIn a inout TarTo w TarHead h → v {
    ? ! ( tar_name_ok ( string_data . h path ) ) {
        ( __tar_oops w . h path `leads out of the directory; left out` )
        ( __tar_leave a h )
        ^
    } {}
    ? . h sparse {
        ( __tar_oops w . h path `a file with holes; left out` )
        ( __tar_leave a h )
        ^
    } {}
    ? == . h typeflag 48 { ( __tar_unfile a w h ) ^ } {}
    ? . w to_stdout { ( __tar_leave a h ) ^ } {}
    ? == . h typeflag 53 { ( __tar_undir w h ) ^ } {}
    ? == . h typeflag 49 { ( __tar_hard_link w h ) ^ } {}
    ? == . h typeflag 50 { ( __tar_symlink w h ) ^ } {}
    ( __tar_oops w . h path `a device or a FIFO; left out` )
    ( __tar_leave a h )
}

// Past the bytes of a member that nobody wants.
@ __tar_leave inout TarIn a TarHead h → v {
    ? ! ( __tar_pass a + . h size ( tar_padding . h size ) ) { ( __tar_bad a `short read` ) } {}
}

@ __tar_undir inout TarTo w TarHead h → v {
    : String full ( __tar_place w . h path )
    // Something else of this name makes room, a link to a directory, too.
    ?? ( fs_lstat ( string_data full ) ) {
        T st → { ? & ! ( stat_is_dir st ) ! ( __tar_room w . h path full ) { ^ } {} }
        F _ → {}
    }
    ?? ( dir_create_all ( string_data full ) ) {
        T _ → {
            : String id ?? ( fs_lstat ( string_data full ) ) { T st → ( __tar_id st ) F _ → ( string_new ) }
            : String at ?? ( path_canonical ( path_new ( string_data full ) ) ) { T p → ( string_from ( path_str p ) ) F _ → full }
            : ( Slice u ) name ( string_bytes at )
            : ~ i depth 0
            : ~ i k 0
            ~ < k ( slice_len [u] name ) { ? == 47 # i ( slice_at [u] name k ) { = depth + depth 1 } {} = k + k 1 }
            ( vec_push [TarDir] . w dirs @ TarDir { at id depth ( vec_len [TarDir] . w dirs ) h } )
        }
        F e → { ( __tar_oops w . h path ( bx_ioerr e ) ) }
    }
}

@ __tar_hard_link inout TarTo w TarHead h → v {
    ? ! ( tar_name_ok ( string_data . h link ) ) {
        ( __tar_oops w . h path `a link to something outside of the directory; left out` )
        ^
    } {}
    : String full ( __tar_place w . h path )
    : String first ( __tar_place w . h link )
    : FileStat st ?? ( fs_lstat ( string_data first ) ) {
        T x → x
        F e → {
            ( __tar_oops w . h path ( bx_ioerr e ) )
            ?? ( dir_create_all ( string_data ( path_dirname ( string_data full ) ) ) ) { T _ → {} F _ → {} }
            ^
        }
    }
    // (One that is there already, or a link to itself.)
    : String id ( __tar_id st )
    ? ?? ( fs_lstat ( string_data full ) ) { T there → ( string_eq id ( __tar_id there ) ) F _ → F } { ^ } {}
    ? ! ( __tar_room w . h path full ) { ^ } {}
    ?? ( fs_link ( string_data first ) ( string_data full ) ) { T _ → {} F e → { ( __tar_oops w . h path ( bx_ioerr e ) ) ^ } }
    // One more name for an empty file is one more link to make of it.
    ?? ( map_get [String i] . w standing id \ String k → i { ^ ( hash_string ( string_data k ) ) } \ String a String b → b { ^ ( string_eq a b ) } ) {
        T k → {
            : TarWait one ( vec_at [TarWait] . w waits k )
            ( vec_push [TarWait] . w waits @ TarWait { ( __tar_resolved full ) ( string_clone . one target ) . one mtime id k } )
            ( vec_push [i] . w over 0 )
        }
        F _ → {}
    }
}

@ __tar_symlink inout TarTo w TarHead h → v {
    : String full ( __tar_place w . h path )
    ? ! ( __tar_room w . h path full ) { ^ } {}
    ? ( tar_name_ok ( string_data . h link ) ) {
        ?? ( fs_symlink ( string_data . h link ) ( string_data full ) ) {
            T _ → { ?? ( fs_set_times ( string_data full ) . h mtime 0 . h mtime 0 F ) { T _ → {} F _ → {} } }
            F e → { ( __tar_oops w . h path ( bx_ioerr e ) ) }
        }
        ^
    } {}
    ?? ( file_create ( string_data full ) ) { T _ → {} F e → { ( __tar_oops w . h path ( bx_ioerr e ) ) ^ } }
    ?? ( set_permissions ( string_data full ) 0 ) { T _ → {} F _ → {} }
    ?? ( fs_lstat ( string_data full ) ) {
        T st → {
            : i k ( vec_len [TarWait] . w waits )
            ( vec_push [TarWait] . w waits @ TarWait { ( __tar_resolved full ) ( string_clone . h link ) . h mtime ( __tar_id st ) k } )
            ( vec_push [i] . w over 0 )
            : ?i _none ( map_set [String i] . w standing ( __tar_id st ) k \ String x → i { ^ ( hash_string ( string_data x ) ) } \ String a String b → b { ^ ( string_eq a b ) } )
        }
        F e → { ( __tar_oops w . h path ( bx_ioerr e ) ) }
    }
}

// The links that waited, where their empty files still are, and then what the
// archive says of directories, the innermost first.
@ __tar_after inout TarTo w → v {
    : i n ( vec_len [TarWait] . w waits )
    : ( Vec i ) made ( vec_zeroed [i] n )  // of the first one of a file: 1 + which has become the link
    : ~ i k 0
    ~ < k n {
        : TarWait one ( vec_at [TarWait] . w waits k )
        : s at ( string_data . one at )
        : b there & == 0 ( vec_at [i] . w over . one first ) ?? ( fs_lstat at ) { T st → ( string_eq . one id ( __tar_id st ) ) F _ → F }
        ? there {
            : i before ( vec_at [i] made . one first )
            ?? ( file_delete at ) { T _ → {} F _ → {} }
            : !v IoErr r ? > before 0 ( fs_link ( string_data . ( vec_at [TarWait] . w waits - before 1 ) at ) at ) ( fs_symlink ( string_data . one target ) at )
            ?? r {
                T _ → {
                    ? == before 0 { ( vec_put [i] made . one first + k 1 ) } {}
                    ?? ( fs_set_times at . one mtime 0 . one mtime 0 F ) { T _ → {} F _ → {} }
                }
                F e → { ( __tar_oops w . one at ( bx_ioerr e ) ) }
            }
        } {}
        = k + k 1
    }
    ( sort_by [TarDir] . w dirs \ TarDir a TarDir b → i { ^ ? != . a depth . b depth - . b depth . a depth - . a nr . b nr } )
    = k 0
    ~ < k ( vec_len [TarDir] . w dirs ) {
        : TarDir dir ( vec_at [TarDir] . w dirs k )
        // (Unless it has made room for something else, which may have its number.)
        : i since ?? ( map_get [String i] . w gone . dir id \ String x → i { ^ ( hash_string ( string_data x ) ) } \ String a String b → b { ^ ( string_eq a b ) } ) { T n → n F _ → 0 }
        ? && >= . dir nr since ?? ( fs_lstat ( string_data . dir at ) ) { T st → && ( stat_is_dir st ) ( string_eq . dir id ( __tar_id st ) ) F _ → F } { ( __tar_finish w . dir h . dir at ) } {}
        = k + k 1
    }
}

// ── tar ───────────────────────────────────────────────────────────

@ ap_tar ( Vec String ) argv → i {
    // `tar cf x.tar dir` — the leading bundle with no dash is the
    // historical spelling and still the common one.
    : ( Vec String ) av ( vec_new [String] )
    : i argn ( vec_len [String] argv )
    ( vec_push [String] av ( string_from ( bx_at argv 0 ) ) )
    : ~ i ai 1
    ? & > argn 1 != 45 ( nurl_str_get ( bx_at argv 1 ) 0 ) {
        : String dashed ( string_from `-` )
        ( string_push_str dashed ( bx_at argv 1 ) )
        ( vec_push [String] av dashed )
        = ai 2
    } {}
    ~ < ai argn {
        ( vec_push [String] av ( string_from ( bx_at argv ai ) ) )
        = ai + ai 1
    }
    : BxOpts o ( bx_getopt av 1 `cxtvf:C:zOkp` `create=c,extract=x,list=t,verbose=v,file=f,directory=C,gzip=z,to-stdout=O,keep-old-files=k,preserve-permissions=p,same-permissions=p` )
    ? ! ( bx_ok o ) { ^ 1 } {}
    : b list ( bx_has o `t` )
    ? > + + ? list 1 0 ? ( bx_has o `c` ) 1 0 ? ( bx_has o `x` ) 1 0 1 {
        ( bx_err `only one of -c, -x and -t` )
        ^ 1
    } {}
    : s file ? ( bx_has o `f` ) ( bx_val o `f` ) `-`
    ? ( bx_has o `c` ) { ^ ( __tar_create o file ) } {}
    ? | list ( bx_has o `x` ) { ^ ( __tar_read o file list ) } {}
    ( bx_err `you must specify one of -c, -x or -t` )
    ^ 1
}

@ __tar_create BxOpts o s file → i {
    // (Before the archive's file is made, or one that is there emptied.)
    : i n ( bx_operand_count o )
    ? == n 0 {
        ( bx_err `empty archive` )
        ^ 1
    } {}
    : ~ File f ( file_none )
    : ~ i dev -1
    : ~ i ino -1
    ? ! ( bx_is_stdin file ) {
        ?? ( file_create file ) {
            T x → { = f x }
            F e → {
                ( bx_err_at file ( bx_ioerr e ) )
                ^ 1
            }
        }
        ?? ( fs_stat file ) { T st → { = dev . st dev = ino . st ino } F _ → {} }
    } {}
    ? ( bx_has o `C` ) {
        ?? ( env_chdir ( bx_val o `C` ) ) {
            T _ → {}
            F e → {
                ( bx_err_at ( bx_val o `C` ) ( bx_ioerr e ) )
                ^ 1
            }
        }
    } {}
    : ~ TarOut w @ TarOut { ( __sink f ( bx_has o `z` ) 6 file ) ( bx_has o `v` ) ( bx_is_stdin file ) dev ino ( map_new [String String] ) -1 -1 ( string_new ) ( string_new ) F T }
    : ~ i i 0
    ~ & < i n . . w out ok {
        ( __tar_add w ( bx_operand o i ) )
        = i + i 1
    }
    ( __sink_put . w out ( vec_zeroed [u] TAR_END_BYTES ) )
    ( __sink_end . w out )
    ^ ? & . w ok . . w out ok 0 1
}

@ __tar_read BxOpts o s file b list → i {
    : b verbose ( bx_has o `v` )
    ? && & ! list ! ( bx_has o `O` ) && ( bx_has o `C` ) ! ?? ( fs_stat ( bx_val o `C` ) ) { T st → ( stat_is_dir st ) F _ → F } {
        ( bx_err_at ( bx_val o `C` ) `no such directory` )
        ^ 1
    } {}
    : ~ TarIn a ( __tar_open file ( bx_has o `z` ) )
    : ~ TarTo w ( __tar_to o )
    : ( Vec i ) used ( vec_zeroed [i] ( bx_operand_count o ) )
    : ~ b more T
    ~ more {
        ?? ( __tar_next a ) {
            F _ → { = more F }
            T head → {
                : ~ TarHead h head
                ? ! list {
                    : ~ b said . w slash_said
                    = . h path ( __tar_inside ( string_data . h path ) said )
                    ? == . h typeflag 49 { = . h link ( __tar_inside ( string_data . h link ) said ) } {}
                    = . w slash_said said
                } {}
                ? ! ( __tar_wanted o ( string_data . h path ) used ) { ( __tar_leave a h ) } {
                    ? | list verbose {
                        : String line ( string_new )
                        ( __tar_line line h & list verbose )
                        ? & . w to_stdout ! list { ( nurl_eprint ( string_data line ) ) } { ( bx_write line ) }
                    } {}
                    ? list { ( __tar_leave a h ) } { ( __tar_extract a w h ) }
                }
            }
        }
    }
    ? . a ok { ( __tar_drain a ) } {}
    ? & ! list ! . w to_stdout { ( __tar_after w ) } {}
    : ~ i k 0
    ~ < k ( bx_operand_count o ) {
        ? == 0 ( vec_at [i] used k ) {
            ( bx_err_at ( bx_operand o k ) `not found in archive` )
            = . w ok F
        } {}
        = k + k 1
    }
    ^ ? & . a ok . w ok 0 1
}
