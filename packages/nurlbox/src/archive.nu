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
    b ok
}

@ __sink sink File file b packed i level s name → BxSink { ^ @ BxSink { file packed ( gzip_init level ) ( string_from name ) T } }

// What is ready goes out; a failure is reported once.
@ __sink_raw inout BxSink k ( Vec u ) bytes → v {
    ? ! . k ok { ^ } {}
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

// All of `src` through gzip, or back (`k` is `packed` then not), to `k`.
@ __gz_pump inout BxSource src b decompress inout BxSink k s name → b {
    : ~ b ok T
    : ~ Gunzip z ( gunzip_init 0 )
    : ~ b more T
    ~ & more & ok . k ok {
        : ( Vec u ) piece ( bx_next src BX_PIECE ok )
        = more > ( vec_len [u] piece ) 0
        ? ! ok { break } {}
        ? decompress {
            : ( Vec u ) out ( vec_new [u] )
            : !v CompressErr r ? more ( gunzip_update z piece out ) ( gunzip_final z out )
            ( __sink_put k out )
            ?? r {
                T _ → {}
                F e → {
                    ( flush )
                    ( bx_err_at name ( compress_err_name e ) )
                    = ok F
                }
            }
        } { ( __sink_put k piece ) }
    }
    ( __sink_end k )
    ^ & ok . k ok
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
            // (A test writes nowhere.)
            : ?File none ? test ( __gz_nowhere ) @ ?File { T ( file_none ) }
            ?? none {
                T f → {
                    : ~ BxSink k ( __sink f ! decompress level `standard output` )
                    : ~ BxSource src ( bx_source p )
                    ? ! ( __gz_pump src decompress k p ) { = rc 1 } {}
                }
                F _ → { = rc 1 }
            }
        } { ? ! ( __gz_file p decompress level ( bx_has o `k` ) ( bx_has o `f` ) ) { = rc 1 } {} }
        = i + i 1
    }
    ^ rc
}

@ __gz_nowhere → ?File { ^ ?? ( file_create `/dev/null` ) { T f → @ ?File { T f } F _ → @ ?File { F } } }

// `p` in a file beside it, with its mode and time, and then `p` goes unless
// `keep`: that is what makes `gzip x` leave only `x.gz`. Nothing that is there is
// written over (without `force`), and what is not whole does not stay.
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
    ?? ( file_create to ) {
        F e → {
            ( bx_err_at to ( bx_ioerr e ) )
            ^ F
        }
        T f → {
            : ~ BxSink k ( __sink f ! decompress level to )
            : ~ BxSource src ( bx_source p )
            ? ! ( __gz_pump src decompress k p ) {
                ?? ( file_delete to ) { T _ → {} F _ → {} }
                ^ F
            } {}
        }
    }
    ?? ( set_permissions to ( stat_mode_bits st ) ) { T _ → {} F _ → {} }
    ?? ( fs_set_times to . st atime . st atime_ns . st mtime . st mtime_ns T ) { T _ → {} F _ → {} }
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

// The name `path` has in an archive: a relative one.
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
            : ~ TarHead h ( tar_head ( string_data ( __tar_inside path said ) ) 48 )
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
            ? > . st nlink 1 {
                : String id ( string_new )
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
                : ?String _before ( map_set [String String] . w first id ( string_clone . h path ) \ String k → i { ^ ( hash_string ( string_data k ) ) } \ String a String b → b { ^ ( string_eq a b ) } )
            } {}
            ? ( stat_is_symlink st ) {
                ?? ( fs_readlink path ) {
                    T target → {
                        = . h typeflag 50
                        = . h link target
                        ( __tar_member w h )
                    }
                    F e → { ( __tar_failed w path e ) }
                }
                ^
            } {}
            ? ( stat_is_file st ) {
                = . h size . st size
                ( __tar_file w h path )
                ^
            } {}
            // (A device's numbers are not kept: only a FIFO is whole without.)
            ? == ( stat_kind st ) FS_KIND_FIFO {
                = . h typeflag 54
                ( __tar_member w h )
                ^
            } {}
            ( bx_err_at path `neither a file, a directory, a link nor a FIFO; left out` )
            = . w ok F
        }
    }
}

@ __tar_member inout TarOut w TarHead h → v {
    ( __tar_say w ( string_data . h path ) )
    ( __sink_put . w out ( tar_head_bytes h ) )
}

@ __tar_file inout TarOut w TarHead h s path → v {
    // Opened before its header is written: a file that cannot be read is no
    // member.
    : File f ?? ( file_open path ) {
        T x → x
        F e → { ( __tar_failed w path e ) ^ }
    }
    ( __tar_member w h )
    // The header has said how many bytes come: a file that grows is cut there,
    // one that shrinks is filled up.
    : ~ i left . h size
    ~ & > left 0 . . w out ok {
        ?? ( file_read_chunk f ? < left BX_PIECE left BX_PIECE ) {
            T piece → {
                ? == ( vec_len [u] piece ) 0 {
                    ( bx_err_at path `file shrank; filled up with zeros` )
                    = . w ok F
                    ~ > left 0 {
                        : i n ? < left BX_PIECE left BX_PIECE
                        ( __sink_put . w out ( vec_zeroed [u] n ) )
                        = left - left n
                    }
                } {
                    ( __sink_put . w out piece )
                    = left - left ( vec_len [u] piece )
                }
            }
            F e → {
                ( __tar_failed w path e )
                ( __sink_put . w out ( vec_zeroed [u] left ) )
                = left 0
            }
        }
    }
    ( __sink_put . w out ( vec_zeroed [u] ( tar_padding . h size ) ) )
}

// ── tar: reading ──────────────────────────────────────────────────

// An archive as it comes, through gunzip if it is one of those.
: TarIn {
    BxSource src
    b packed
    Gunzip z
    ( Vec u ) buf  // bytes of the archive, not used yet from `at` on
    i at
    b more
    b ok
    String name
}

// The next piece, unpacked, on the end of `buf`. F at the end.
@ __tar_fetch inout TarIn a → b {
    ? | ! . a more ! . a ok { ^ F } {}
    ( bytes_drop_front . a buf . a at )
    = . a at 0
    : ~ b ok T
    : ( Vec u ) piece ( bx_next . a src BX_PIECE ok )
    ? ! ok { = . a ok F ^ F } {}
    = . a more > ( vec_len [u] piece ) 0
    ? ! . a packed {
        ( bytes_extend_bytes . a buf piece )
        ^ . a more
    } {}
    : !v CompressErr r ? . a more ( gunzip_update . a z piece . a buf ) ( gunzip_final . a z . a buf )
    ?? r {
        T _ → {}
        F e → {
            ( bx_err_at ( string_data . a name ) ( compress_err_name e ) )
            = . a ok F
        }
    }
    ^ . a ok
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
    : ~ TarIn a @ TarIn { ( bx_source file ) F ( gunzip_init 0 ) ( vec_new [u] ) 0 T T ( string_from file ) }
    // A gzip member starts 1f 8b; `-z` is then a formality rather than a
    // requirement, which is what every modern tar does.
    ( __tar_ready a 2 )
    ? & & . a ok >= ( vec_len [u] . a buf ) 2 & == 31 # i ( vec_at [u] . a buf 0 ) == 139 # i ( vec_at [u] . a buf 1 ) {
        = . a packed T
        : ( Vec u ) raw . a buf
        = . a buf ( vec_new [u] )
        ?? ( gunzip_update . a z raw . a buf ) {
            T _ → {}
            F e → { ( bx_err_at file ( compress_err_name e ) ) = . a ok F }
        }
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
    : ~ TarScan t ( tar_scan )
    ~ . a ok {
        ? ! ( __tar_ready a 512 ) {
            // (An archive may end without its zeros.)
            ? & . a ok > ( vec_len [u] . a buf ) . a at { ( __tar_bad a `short read` ) } {}
            ^ @ ?TarHead { F }
        } {}
        : ( Vec u ) block ( __tar_take a 512 )
        ?? ( tar_scan_block t ( slice_from_vec [u] block ) ) {
            F e → { ( __tar_bad a ( tar_err_name e ) ) }
            T kind → {
                ?? kind {
                    TarEnd → { ^ @ ?TarHead { F } }
                    TarMember h → { ^ @ ?TarHead { T h } }
                    TarMore n → {
                        ? ( __tar_ready a + n ( tar_padding n ) ) {
                            : ( Vec u ) data ( __tar_take a + n ( tar_padding n ) )
                            ( vec_truncate [u] data n )
                            ?? ( tar_scan_more t data ) { T _ → {} F e → { ( __tar_bad a ( tar_err_name e ) ) } }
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

// What waits for the end: links, so that no member is written through one the
// archive itself has made, and the directories' modes and times.
: TarAfter {
    ( Vec TarHead ) links
    ( Vec TarHead ) dirs
}

: TarTo {
    s dest
    b keep  // -k: what is there stays
    b to_stdout
    b slash_said
    b ok
}

@ __tar_oops inout TarTo w String path s why → v {
    ( bx_err_at ( string_data path ) why )
    = . w ok F
}

@ __tar_place TarTo w String name → String { ^ ( path_join . w dest ( string_data name ) ) }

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
            ? ( stat_is_dir st ) { ( __tar_oops w name `there is a directory of this name` ) ^ F } {}
            // (Not written into: it may have other names, or be a link to
            // somewhere else.)
            ?? ( file_delete ( string_data full ) ) { T _ → { ^ T } F e → { ( __tar_oops w name ( bx_ioerr e ) ) ^ F } }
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
            ?? ( file_create ( string_data full ) ) {
                T x → { = f x = write T }
                F e → { ( __tar_oops w . h path ( bx_ioerr e ) ) }
            }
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

// The mode and the time that the archive has for it.
@ __tar_finish inout TarTo w TarHead h String full → v {
    ?? ( set_permissions ( string_data full ) . h mode ) { T _ → {} F e → { ( __tar_oops w . h path ( bx_ioerr e ) ) } }
    ?? ( fs_set_times ( string_data full ) . h mtime 0 . h mtime 0 T ) { T _ → {} F e → { ( __tar_oops w . h path ( bx_ioerr e ) ) } }
}

@ __tar_extract inout TarIn a inout TarTo w TarHead h TarAfter after → v {
    ? ! ( tar_name_ok ( string_data . h path ) ) {
        ( __tar_oops w . h path `leads out of the directory; left out` )
        ( __tar_pass a + . h size ( tar_padding . h size ) )
        ^
    } {}
    ? == . h typeflag 48 { ( __tar_unfile a w h ) ^ } {}
    ? . w to_stdout { ^ } {}
    ? == . h typeflag 53 {
        ?? ( dir_create_all ( string_data ( __tar_place w . h path ) ) ) {
            T _ → { ( vec_push [TarHead] . after dirs h ) }
            F e → { ( __tar_oops w . h path ( bx_ioerr e ) ) }
        }
        ^
    } {}
    ? | == . h typeflag 49 == . h typeflag 50 {
        ? & == . h typeflag 49 ! ( tar_name_ok ( string_data . h link ) ) {
            ( __tar_oops w . h path `a link to something outside of the directory; left out` )
        } { ( vec_push [TarHead] . after links h ) }
        ^
    } {}
    ( __tar_oops w . h path `a device or a FIFO; left out` )
    ( __tar_pass a + . h size ( tar_padding . h size ) )
}

// Hard links first, then symlinks, then the hard links whose first name is a
// symlink.
@ __tar_after inout TarTo w TarAfter after → v {
    : ( Vec TarHead ) links . after links
    : ( Vec TarHead ) waiting ( vec_new [TarHead] )
    : ~ i k 0
    ~ < k ( vec_len [TarHead] links ) {
        : TarHead h ( vec_at [TarHead] links k )
        ? == . h typeflag 49 {
            ? ( file_exists_itself ( string_data ( __tar_place w . h link ) ) ) { ( __tar_link w h ) } { ( vec_push [TarHead] waiting h ) }
        } {}
        = k + k 1
    }
    = k 0
    ~ < k ( vec_len [TarHead] links ) {
        : TarHead h ( vec_at [TarHead] links k )
        ? == . h typeflag 50 { ( __tar_link w h ) } {}
        = k + k 1
    }
    = k 0
    ~ < k ( vec_len [TarHead] waiting ) {
        ( __tar_link w ( vec_at [TarHead] waiting k ) )
        = k + k 1
    }
    // The innermost first: a directory's time changes with what is put in it.
    : ( Vec TarHead ) dirs . after dirs
    = k ( vec_len [TarHead] dirs )
    ~ > k 0 {
        = k - k 1
        : TarHead h ( vec_at [TarHead] dirs k )
        ( __tar_finish w h ( __tar_place w . h path ) )
    }
}

@ file_exists_itself s path → b { ^ ?? ( fs_lstat path ) { T _ → T F _ → F } }

@ __tar_link inout TarTo w TarHead h → v {
    : String full ( __tar_place w . h path )
    ? ! ( __tar_room w . h path full ) { ^ } {}
    : !v IoErr r ? == . h typeflag 50 ( fs_symlink ( string_data . h link ) ( string_data full ) )
    ( fs_link ( string_data ( __tar_place w . h link ) ) ( string_data full ) )
    ?? r { T _ → {} F e → { ( __tar_oops w . h path ( bx_ioerr e ) ) } }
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
    : BxOpts o ( bx_getopt av 1 `cxtvf:C:zOkp` `create=c,extract=x,list=t,verbose=v,file=f,directory=C,gzip=z,to-stdout=O,keep-old-files=k` )
    ? ! ( bx_ok o ) { ^ 1 } {}
    : b list ( bx_has o `t` )
    : s file ? ( bx_has o `f` ) ( bx_val o `f` ) `-`
    ? ( bx_has o `c` ) { ^ ( __tar_create o file ) } {}
    ? | list ( bx_has o `x` ) { ^ ( __tar_read o file list ) } {}
    ( bx_err `you must specify one of -c, -x or -t` )
    ^ 1
}

@ __tar_create BxOpts o s file → i {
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
    : i n ( bx_operand_count o )
    ? == n 0 {
        ( bx_err `empty archive` )
        ^ 1
    } {}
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
    : ~ TarIn a ( __tar_open file ( bx_has o `z` ) )
    : ~ TarTo w @ TarTo { ? ( bx_has o `C` ) ( bx_val o `C` ) `.` ( bx_has o `k` ) ( bx_has o `O` ) F T }
    : TarAfter after @ TarAfter { ( vec_new [TarHead] ) ( vec_new [TarHead] ) }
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
                    = . w slash_said said
                } {}
                ? ! ( __tar_wanted o ( string_data . h path ) used ) {
                    ? ! ( __tar_pass a + . h size ( tar_padding . h size ) ) { ( __tar_bad a `short read` ) } {}
                } {
                    ? | list verbose {
                        : String line ( string_new )
                        ( __tar_line line h & list verbose )
                        ? & . w to_stdout ! list { ( nurl_eprint ( string_data line ) ) } { ( bx_write line ) }
                    } {}
                    ? list {
                        ? ! ( __tar_pass a + . h size ( tar_padding . h size ) ) { ( __tar_bad a `short read` ) } {}
                    } { ( __tar_extract a w h after ) }
                }
            }
        }
    }
    ? & ! list ! . w to_stdout { ( __tar_after w after ) } {}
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
