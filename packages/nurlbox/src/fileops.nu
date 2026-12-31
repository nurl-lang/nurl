// nurlbox/fileops.nu — the applets that touch the filesystem.
//
// ls / stat / mkdir / rmdir / rm / cp / mv / ln / touch / readlink /
// realpath / truncate / chmod / mktemp.
//
// Everything here goes through `fs_lstat` rather than `fs_stat` when it
// walks: a recursive remove or copy that follows a symlink leaves the
// tree it was given, which is the difference between deleting a
// directory and deleting whatever it happened to point at.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/posix.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/pfile.nu`
$ `stdlib/std/path.nu`
$ `stdlib/std/sort.nu`
$ `stdlib/std/cmp.nu`
$ `stdlib/std/hash.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/term.nu`
$ `stdlib/ext/env.nu`
$ `bx.nu`
$ `stdlib/core/slice.nu`

// ── A directory entry, with the metadata a listing needs ──────────

: BxEnt {
    String name
    i mode
    i size
    i mtime
    i nlink
    i uid
    i gid
    i blocks
    i ino
    b ok  // F when the entry could not be stat'ed at all
}

@ __ent_of s dir s name b follow → BxEnt {
    : String full ? == ( nurl_str_len dir ) 0 ( string_from name ) ( path_join dir name )
    : ~ i mode 0
    : ~ i size 0
    : ~ i mtime 0
    : ~ i nlink 0
    : ~ i uid 0
    : ~ i gid 0
    : ~ i blocks 0
    : ~ i ino 0
    : ~ b ok F
    : !FileStat IoErr r ? follow ( fs_stat ( string_data full ) ) ( fs_lstat ( string_data full ) )
    ?? r {
        T st → {
            = mode . st mode
            = size . st size
            = mtime . st mtime
            = nlink . st nlink
            = uid . st uid
            = gid . st gid
            = blocks . st blocks
            = ino . st ino
            = ok T
        }
        F _ → {}
    }
    // ONE struct literal, so exactly one name String is ever allocated.
    // Building a blank entry first and reassigning it leaked that first
    // String: auto-drop registers a struct field at the literal that
    // allocated it, and a reassignment of the binding does not reach
    // back for the fields of the value it replaced.
    ^ @ BxEnt { ( string_from name ) mode size mtime nlink uid gid blocks ino ok }
}

// ── ls ────────────────────────────────────────────────────────────

: i LS_ALL 1  // -a
: i LS_LONG 2  // -l
: i LS_ONE 4  // -1
: i LS_DIRS 8  // -d
: i LS_REVERSE 16  // -r
: i LS_TIME 32  // -t
: i LS_SIZE_SORT 64  // -S
: i LS_RECURSE 128  // -R
: i LS_ALMOST 256  // -A
: i LS_CLASSIFY 512  // -F
: i LS_INODE 1024  // -i
: i LS_HUMAN 2048  // -h
: i LS_NUMERIC 4096  // -n
: i LS_BLOCKS 8192  // -s
: i LS_SLASH 16384  // -p
: i LS_COLUMNS 32768  // -C / a tty

// 1024-based sizes the way `-h` prints them: 4.0K, 1.5M, 12G.
@ bx_human i n → String {
    : String out ( string_new )
    ? < n 1024 {
        ( string_push_int out n )
        ^ out
    } {}
    : s units `KMGTPE`
    : ~ i v n
    : ~ i unit -1
    : ~ i rem 0
    ~ & >= v 1024 < unit 5 {
        = rem - v * / v 1024 1024
        = v / v 1024
        = unit + unit 1
    }
    // One decimal below 10, none above — `9.9K`, then `10K`.
    ? < v 10 {
        : i tenth / + * rem 10 512 1024
        : ~ i whole v
        : ~ i frac tenth
        ? >= frac 10 { = whole + whole 1 = frac 0 } {}
        ( string_push_int out whole )
        ( string_push_char out 46 )
        ( string_push_int out frac )
    } {
        ( string_push_int out ? >= rem 512 + v 1 v )
    }
    ( string_push_char out ( nurl_str_get units unit ) )
    ^ out
}

@ __ls_suffix i flags i mode → i {
    : i k ( nurl_stat_kind mode )
    ? == k FS_KIND_DIR { ^ ? != 0 & flags | LS_CLASSIFY LS_SLASH 47 0 } {}
    ? == 0 & flags LS_CLASSIFY { ^ 0 } {}
    ? == k FS_KIND_SYMLINK { ^ 64 } {}
    ? == k FS_KIND_FIFO { ^ 124 } {}
    ? == k FS_KIND_SOCKET { ^ 61 } {}
    ? & == k FS_KIND_FILE != 0 & mode 73 { ^ 42 } {}
    ^ 0
}

// `Aug 27 14:03` for something in the last six months, `Aug 27  2024`
// for anything older — the rule every ls has followed since v7.
@ __ls_time String out i mtime i now → v {
    : Time t ( time_local mtime )
    : String mon ( time_format t `%b %e ` )
    ( string_append out mon )
    ? | > mtime + now 3600 < mtime - now 15552000 {
        ( string_push_char out 32 )
        : String y ( time_format t `%Y` )
        ( string_append out y )
    } {
        : String hm ( time_format t `%H:%M` )
        ( string_append out hm )
    }
}

@ __push_right String out s text i width → v {
    : ~ i k - width ( nurl_str_len text )
    ~ > k 0 { ( string_push_char out 32 ) = k - k 1 }
    ( string_push_str out text )
}

// `%-N.Ns` — pad on the right, and TRUNCATE at N, which is what keeps
// a long user name from shifting every column after it.
@ __push_left String out s text i width → v {
    : i n ( nurl_str_len text )
    : i take ? > n width width n
    ( string_push_window out ( slice_of_str text ) 0 take )
    : ~ i k - width take
    ~ > k 0 { ( string_push_char out 32 ) = k - k 1 }
}

@ __ls_owner i id b numeric b group → String {
    ? numeric { ^ ( string_from ( nurl_str_int id ) ) } {}
    : ?String r ? group ( fs_group_name id ) ( fs_user_name id )
    ?? r {
        T n → { ^ n }
        F _ → { ^ ( string_from ( nurl_str_int id ) ) }
    }
}

@ __ls_cmp BxEnt a BxEnt b i flags → i {
    : ~ i r 0
    ? != 0 & flags LS_TIME {
        = r ( cmp_int . b mtime . a mtime )
        ? == r 0 { = r ( cmp_string . a name . b name ) } {}
    } {
        ? != 0 & flags LS_SIZE_SORT {
            = r ( cmp_int . b size . a size )
            ? == r 0 { = r ( cmp_string . a name . b name ) } {}
        } {
            = r ( cmp_string . a name . b name )
        }
    }
    ^ ? != 0 & flags LS_REVERSE - 0 r r
}

// One entry, long form, into `out`. The column widths are busybox's
// fixed ones — nlink %4, user and group %-8.8s, size %9 (or %7 under
// -h) — not widths computed from the listing, so two `ls -l` runs over
// different directories still line up when you read them side by side.
@ __ls_long BxEnt e s dir i flags i now → v {
    : String out ( string_new )
    ? != 0 & flags LS_INODE {
        ( bx_push_int out . e ino 7 32 )
        ( string_push_char out 32 )
    } {}
    ? != 0 & flags LS_BLOCKS {
        ( __push_right out ( nurl_str_int / . e blocks 2 ) 6 )
        ( string_push_char out 32 )
    } {}
    : FileStat st @ FileStat { . e mode . e size . e mtime 0 . e uid . e gid . e nlink . e ino 0 0 . e blocks 0 0 0 0 0 }
    : String modes ( stat_mode_string st )
    ( string_append out modes )
    ( string_push_char out 32 )
    ( __push_right out ( nurl_str_int . e nlink ) 4 )
    ( string_push_char out 32 )
    : String un ( __ls_owner . e uid != 0 & flags LS_NUMERIC F )
    ( __push_left out ( string_data un ) 8 )
    ( string_push_char out 32 )
    : String gn ( __ls_owner . e gid != 0 & flags LS_NUMERIC T )
    ( __push_left out ( string_data gn ) 8 )
    ( string_push_char out 32 )
    ? != 0 & flags LS_HUMAN {
        : String h ( bx_human . e size )
        ( __push_right out ( string_data h ) 7 )
    } {
        ( __push_right out ( nurl_str_int . e size ) 9 )
    }
    ( string_push_char out 32 )
    ( __ls_time out . e mtime now )
    ( string_push_char out 32 )
    ( string_append out . e name )
    : i sfx ( __ls_suffix flags . e mode )
    ? != sfx 0 { ( string_push_char out sfx ) } {}
    ? == ( nurl_stat_kind . e mode ) FS_KIND_SYMLINK {
        : String full ? == ( nurl_str_len dir ) 0 ( string_clone . e name ) ( path_join dir ( string_data . e name ) )
        ?? ( fs_readlink ( string_data full ) ) {
            T tgt → {
                ( string_push_str out ` -> ` )
                ( string_append out tgt )
            }
            F _ → {}
        }
    } {}
    ( string_push_char out 10 )
    ( bx_write out )
}

@ __ls_name_only BxEnt e i flags → v {
    : String out ( string_new )
    ? != 0 & flags LS_INODE {
        ( bx_push_int out . e ino 7 32 )
        ( string_push_char out 32 )
    } {}
    ? != 0 & flags LS_BLOCKS {
        ( __push_right out ( nurl_str_int / . e blocks 2 ) 6 )
        ( string_push_char out 32 )
    } {}
    ( string_append out . e name )
    : i sfx ( __ls_suffix flags . e mode )
    ? != sfx 0 { ( string_push_char out sfx ) } {}
    ( string_push_char out 10 )
    ( bx_write out )
}

// Down-then-across columns, the layout `ls` uses on a terminal.
@ __ls_columns ( Vec BxEnt ) ents i flags i width → v {
    : i n ( vec_len [BxEnt] ents )
    ? == n 0 { ^ } {}
    : ~ i widest 0
    : ~ i i 0
    ~ < i n {
        ?? ( vec_get [BxEnt] ents i ) {
            T e → {
                : i w + ( string_len . e name ) ? != 0 ( __ls_suffix flags . e mode ) 1 0
                ? > w widest { = widest w } {}
            }
            F _ → {}
        }
        = i + i 1
    }
    : i colw + widest 2
    : ~ i cols / width colw
    ? < cols 1 { = cols 1 } {}
    ? > cols n { = cols n } {}
    : i rows / + n - cols 1 cols
    : String out ( string_new )
    : ~ i r 0
    ~ < r rows {
        : ~ i c 0
        ~ < c cols {
            : i idx + r * c rows
            ? < idx n {
                ?? ( vec_get [BxEnt] ents idx ) {
                    T e → {
                        ( string_append out . e name )
                        : i sfx ( __ls_suffix flags . e mode )
                        : ~ i used ( string_len . e name )
                        ? != sfx 0 { ( string_push_char out sfx ) = used + used 1 } {}
                        ? < + idx rows n {
                            : ~ i pad - colw used
                            ~ > pad 0 { ( string_push_char out 32 ) = pad - pad 1 }
                        } {}
                    }
                    F _ → {}
                }
            } {}
            = c + c 1
        }
        ( string_push_char out 10 )
        = r + r 1
    }
    ( bx_write out )
}

@ __ls_emit ( Vec BxEnt ) ents s dir i flags i now → v {
    : i n ( vec_len [BxEnt] ents )
    : b longform != 0 & flags LS_LONG
    // `total` counts 1 KiB blocks and is printed for a DIRECTORY
    // listing only — operands named on the command line get none.
    ? & > ( nurl_str_len dir ) 0 != 0 & flags | LS_LONG LS_BLOCKS {
        : ~ i total 0
        : ~ i i 0
        ~ < i n {
            ?? ( vec_get [BxEnt] ents i ) {
                T e → { = total + total / . e blocks 2 }
                F _ → {}
            }
            = i + i 1
        }
        ( nurl_print `total ` )
        ? != 0 & flags LS_HUMAN {
            : String h ( bx_human * total 1024 )
            ( nurl_print ( string_data h ) )
        } { ( nurl_print ( nurl_str_int total ) ) }
        ( nurl_print `\n` )
    } {}
    ? longform {
        : ~ i k 0
        ~ < k n {
            ?? ( vec_get [BxEnt] ents k ) {
                T e → { ( __ls_long e dir flags now ) }
                F _ → {}
            }
            = k + k 1
        }
    } {
        ? != 0 & flags LS_COLUMNS {
            : ~ i width 80
            ?? ( env_get `COLUMNS` ) {
                T c → {
                    : i w ( nurl_str_to_int ( string_data c ) )
                    ? > w 0 { = width w } {}
                }
                F _ → {}
            }
            ( __ls_columns ents flags width )
        } {
            : ~ i k 0
            ~ < k n {
                ?? ( vec_get [BxEnt] ents k ) {
                    T e → { ( __ls_name_only e flags ) }
                    F _ → {}
                }
                = k + k 1
            }
        }
    }
}

// The comparator's flags ride a global rather than a capture: a
// capturing closure handed to a GENERIC callee cannot be proven
// invoke-only, so its heap environment becomes the caller's to free —
// one 16-byte block per `ls`, which LeakSanitizer duly reported. A
// capture-free closure allocates nothing at all.
: ~ i g_ls_sort_flags 0

@ __ls_sort ( Vec BxEnt ) ents i flags → v {
    = g_ls_sort_flags flags
    ( sort_by [BxEnt] ents \ BxEnt a BxEnt b → i { ^ ( __ls_cmp a b g_ls_sort_flags ) } )
}

@ __ls_dir s dir i flags i now b header b more_after → i {
    ?? ( dir_list dir ) {
        F e → {
            ( bx_err_at dir ( bx_ioerr e ) )
            ^ 1
        }
        T names → {
            : ( Vec BxEnt ) ents ( vec_new [BxEnt] )
            ? != 0 & flags LS_ALL {
                ( vec_push [BxEnt] ents ( __ent_of dir `.` F ) )
                ( vec_push [BxEnt] ents ( __ent_of dir `..` F ) )
            } {}
            : i n ( vec_len [String] names )
            : ~ i i 0
            ~ < i n {
                : s nm ( bx_at names i )
                : b hidden == ( nurl_str_get nm 0 ) 46
                ? | ! hidden != 0 & flags | LS_ALL LS_ALMOST {
                    ( vec_push [BxEnt] ents ( __ent_of dir nm F ) )
                } {}
                = i + i 1
            }
            ( __ls_sort ents flags )
            ? header {
                ( nurl_print dir )
                ( nurl_print `:\n` )
            } {}
            ( __ls_emit ents dir flags now )
            : ~ i rc 0
            ? != 0 & flags LS_RECURSE {
                : i m ( vec_len [BxEnt] ents )
                : ~ i k 0
                ~ < k m {
                    ?? ( vec_get [BxEnt] ents k ) {
                        T e → {
                            : s nm ( string_data . e name )
                            ? & == ( nurl_stat_kind . e mode ) FS_KIND_DIR
                            & ! ( bx_streq nm `.` ) ! ( bx_streq nm `..` ) {
                                : String sub ( path_join dir nm )
                                ( nurl_print `\n` )
                                : i one ( __ls_dir ( string_data sub ) flags now T F )
                                ? != one 0 { = rc 1 } {}
                            } {}
                        }
                        F _ → {}
                    }
                    = k + k 1
                }
            } {}
            ^ rc
        }
    }
}

@ ap_ls ( Vec String ) argv → i {
    : BxOpts o ( bx_getopt argv 1 `laAd1rtSRFihnspCUx` `all=a,almost-all=A,long=l,reverse=r,recursive=R,inode=i,human-readable=h,numeric-uid-gid=n,size=s,classify=F,directory=d` )
    : ~ i rc 0
    ? ! ( bx_ok o ) { = rc 1 } {
        : ~ i flags 0
        ? ( bx_has o `a` ) { = flags | flags LS_ALL } {}
        ? ( bx_has o `A` ) { = flags | flags LS_ALMOST } {}
        ? ( bx_has o `l` ) { = flags | flags LS_LONG } {}
        ? ( bx_has o `1` ) { = flags | flags LS_ONE } {}
        ? ( bx_has o `d` ) { = flags | flags LS_DIRS } {}
        ? ( bx_has o `r` ) { = flags | flags LS_REVERSE } {}
        ? ( bx_has o `t` ) { = flags | flags LS_TIME } {}
        ? ( bx_has o `S` ) { = flags | flags LS_SIZE_SORT } {}
        ? ( bx_has o `R` ) { = flags | flags LS_RECURSE } {}
        ? ( bx_has o `F` ) { = flags | flags LS_CLASSIFY } {}
        ? ( bx_has o `p` ) { = flags | flags LS_SLASH } {}
        ? ( bx_has o `i` ) { = flags | flags LS_INODE } {}
        ? ( bx_has o `h` ) { = flags | flags LS_HUMAN } {}
        ? ( bx_has o `n` ) { = flags | flags | LS_NUMERIC LS_LONG } {}
        ? ( bx_has o `s` ) { = flags | flags LS_BLOCKS } {}
        // Columns only when the output is a terminal and nothing asked
        // for one-per-line — the same rule coreutils applies, and the
        // reason `ls | cat` is always one name per line.
        ? & == 0 & flags | LS_LONG LS_ONE | ( bx_has o `C` ) ( term_is_tty 1 ) {
            = flags | flags LS_COLUMNS
        } {}
        : i now ( now_seconds )
        : i nops ( bx_operand_count o )
        : ( Vec BxEnt ) loose ( vec_new [BxEnt] )
        : ( Vec String ) dirs ( vec_new [String] )
        ? == nops 0 {
            ( vec_push [String] dirs ( string_from `.` ) )
        } {
            : ~ i i 0
            ~ < i nops {
                : s p ( bx_operand o i )
                ?? ( fs_lstat p ) {
                    T st → {
                        : ~ b isdir & ( stat_is_dir st ) == 0 & flags LS_DIRS
                        ? & ( stat_is_symlink st ) == 0 & flags LS_DIRS {
                            ?? ( fs_stat p ) {
                                T st2 → { ? ( stat_is_dir st2 ) { = isdir T } {} }
                                F _ → {}
                            }
                        } {}
                        ? isdir {
                            ( vec_push [String] dirs ( string_from p ) )
                        } {
                            ( vec_push [BxEnt] loose ( __ent_of `` p F ) )
                        }
                    }
                    F e → {
                        ( bx_err_at p ( bx_ioerr e ) )
                        = rc 1
                    }
                }
                = i + i 1
            }
        }
        ? > ( vec_len [BxEnt] loose ) 0 {
            ( __ls_sort loose flags )
            ( __ls_emit loose `` flags now )
        } {}
        : i nd ( vec_len [String] dirs )
        : b header | > nd 1 > ( vec_len [BxEnt] loose ) 0
        : ~ i d 0
        ~ < d nd {
            ? | > d 0 > ( vec_len [BxEnt] loose ) 0 { ( nurl_print `\n` ) } {}
            : i one ( __ls_dir ( bx_at dirs d ) flags now | header != 0 & flags LS_RECURSE F )
            ? != one 0 { = rc 1 } {}
            = d + d 1
        }
    }
    ^ rc
}

// ── mkdir / rmdir ─────────────────────────────────────────────────

@ ap_mkdir ( Vec String ) argv → i {
    : BxOpts o ( bx_getopt argv 1 `pm:v` `parents=p,mode=m,verbose=v` )
    : ~ i rc 0
    ? ! ( bx_ok o ) { = rc 1 } {
        : i nops ( bx_operand_count o )
        ? == nops 0 {
            ( bx_err `missing operand` )
            = rc 1
        } {}
        : ~ i mode -1
        ? ( bx_has o `m` ) {
            : i m ( bx_parse_mode ( bx_val o `m` ) 493 )
            ? < m 0 {
                ( bx_err_at ( bx_val o `m` ) `invalid mode` )
                = rc 1
            } { = mode m }
        } {}
        ? == rc 0 {
            : ~ i i 0
            ~ < i nops {
                : s p ( bx_operand o i )
                : !v IoErr r ? ( bx_has o `p` ) ( dir_create_all p ) ( dir_create p )
                ?? r {
                    T _ → {
                        ? ( bx_has o `v` ) {
                            ( nurl_print ( string_data ( bx_name ) ) )
                            ( nurl_print `: created directory '` )
                            ( nurl_print p )
                            ( nurl_print `'\n` )
                        } {}
                        ? >= mode 0 {
                            ?? ( set_permissions p mode ) { T _ → {} F _ → {} }
                        } {}
                    }
                    F e → {
                        // -p makes an existing directory a success, which
                        // is the entire point of the flag.
                        : ~ b fine F
                        ? ( bx_has o `p` ) {
                            ?? ( fs_stat p ) {
                                T st → { ? ( stat_is_dir st ) { = fine T } {} }
                                F _ → {}
                            }
                        } {}
                        ? ! fine {
                            ( bx_err_at p ( bx_ioerr e ) )
                            = rc 1
                        } {}
                    }
                }
                = i + i 1
            }
        } {}
    }
    ^ rc
}

@ ap_rmdir ( Vec String ) argv → i {
    : BxOpts o ( bx_getopt argv 1 `pv` `parents=p,verbose=v` )
    : ~ i rc 0
    ? ! ( bx_ok o ) { = rc 1 } {
        : i nops ( bx_operand_count o )
        ? == nops 0 {
            ( bx_err `missing operand` )
            = rc 1
        } {}
        : ~ i i 0
        ~ < i nops {
            : String p ( string_from ( bx_operand o i ) )
            : ~ b going T
            ~ going {
                = going F
                ?? ( dir_remove ( string_data p ) ) {
                    T _ → {
                        ? ( bx_has o `p` ) {
                            : String parent ( path_dirname ( string_data p ) )
                            ? & > ( string_len parent ) 0 ! ( bx_streq ( string_data parent ) `.` ) {
                                ( string_clear p )
                                ( string_append p parent )
                                = going T
                            } {}
                        } {}
                    }
                    F e → {
                        ( bx_err_at ( string_data p ) ( bx_ioerr e ) )
                        = rc 1
                    }
                }
            }
            = i + i 1
        }
    }
    ^ rc
}

// ── modes ─────────────────────────────────────────────────────────

// An octal mode (`755`, `0644`) or a symbolic one (`u+x`, `a-w`,
// `go=rX`), applied to `base`. Returns -1 when the text is neither.
@ bx_parse_mode s text i base → i {
    : ( Slice u ) text_v ( slice_of_str text )
    : i n ( nurl_str_len text )
    ? == n 0 { ^ -1 } {}
    ? & >= ( slice_byte text_v 0 ) 48 <= ( slice_byte text_v 0 ) 55 {
        : ~ i v 0
        : ~ i k 0
        ~ < k n {
            : i c ( slice_byte text_v k )
            ? ! & >= c 48 <= c 55 { ^ -1 } {}
            = v + * v 8 - c 48
            = k + k 1
        }
        ^ v
    } {}
    : ~ i cur base
    : ~ i i 0
    ~ < i n {
        : ~ i who 0
        : ~ b any_who F
        : ~ b scanning T
        ~ & scanning < i n {
            : i c ( slice_byte text_v i )
            ? == c 117 { = who | who 4 = any_who T = i + i 1 } {
                ? == c 103 { = who | who 2 = any_who T = i + i 1 } {
                    ? == c 111 { = who | who 1 = any_who T = i + i 1 } {
                        ? == c 97 { = who 7 = any_who T = i + i 1 } { = scanning F } } } }
        }
        ? ! any_who { = who 7 } {}
        ? >= i n { ^ -1 } {}
        : i op ( slice_byte text_v i )
        ? ! | == op 43 | == op 45 == op 61 { ^ -1 } {}
        = i + i 1
        : ~ i bits 0
        : ~ b more T
        ~ & more < i n {
            : i c ( slice_byte text_v i )
            ? == c 114 { = bits | bits 4 = i + i 1 } {
                ? == c 119 { = bits | bits 2 = i + i 1 } {
                    ? == c 120 { = bits | bits 1 = i + i 1 } {
                        ? == c 88 { = bits | bits 1 = i + i 1 } {
                            ? == c 115 { = bits | bits 8 = i + i 1 } {
                                ? == c 116 { = bits | bits 16 = i + i 1 } { = more F } } } } } }
        }
        : ~ i mask 0
        ? != 0 & who 4 { = mask | mask << & bits 7 6 } {}
        ? != 0 & who 2 { = mask | mask << & bits 7 3 } {}
        ? != 0 & who 1 { = mask | mask & bits 7 } {}
        ? != 0 & bits 8 {
            ? != 0 & who 4 { = mask | mask 2048 } {}
            ? != 0 & who 2 { = mask | mask 1024 } {}
        } {}
        ? != 0 & bits 16 { = mask | mask 512 } {}
        ? == op 43 { = cur | cur mask } {}
        ? == op 45 { = cur & cur ~ mask } {}
        ? == op 61 {
            : ~ i clear 0
            ? != 0 & who 4 { = clear | clear 448 } {}
            ? != 0 & who 2 { = clear | clear 56 } {}
            ? != 0 & who 1 { = clear | clear 7 } {}
            = cur | & cur ~ clear mask
        } {}
        ? & < i n == ( slice_byte text_v i ) 44 { = i + i 1 } {}
    }
    ^ cur
}

@ __chmod_one s path s spec b recurse b verbose → i {
    : ~ i rc 0
    ?? ( fs_lstat path ) {
        F e → {
            ( bx_err_at path ( bx_ioerr e ) )
            ^ 1
        }
        T st → {
            // A symlink has no mode of its own worth changing; chmod
            // follows it, and chmod on a dangling one is an error.
            ? ! ( stat_is_symlink st ) {
                : i want ( bx_parse_mode spec ( stat_mode_bits st ) )
                ? < want 0 {
                    ( bx_err_at spec `invalid mode` )
                    ^ 1
                } {}
                ?? ( set_permissions path want ) {
                    T _ → {
                        ? verbose {
                            ( nurl_print `mode of '` )
                            ( nurl_print path )
                            ( nurl_print `' changed\n` )
                        } {}
                    }
                    F e2 → {
                        ( bx_err_at path ( bx_ioerr e2 ) )
                        = rc 1
                    }
                }
            } {}
            ? & recurse ( stat_is_dir st ) {
                ?? ( dir_list path ) {
                    T names → {
                        : i n ( vec_len [String] names )
                        : ~ i k 0
                        ~ < k n {
                            : String sub ( path_join path ( bx_at names k ) )
                            : i one ( __chmod_one ( string_data sub ) spec recurse verbose )
                            ? != one 0 { = rc 1 } {}
                            = k + k 1
                        }
                    }
                    F _ → { = rc 1 }
                }
            } {}
        }
    }
    ^ rc
}

@ ap_chmod ( Vec String ) argv → i {
    : BxOpts o ( bx_getopt argv 1 `Rvcf` `recursive=R,verbose=v,changes=c,silent=f` )
    : ~ i rc 0
    ? ! ( bx_ok o ) { = rc 1 } {
        : i nops ( bx_operand_count o )
        ? < nops 2 {
            ( bx_err `usage: chmod [-Rv] MODE FILE...` )
            = rc 1
        } {
            : s spec ( bx_operand o 0 )
            : ~ i i 1
            ~ < i nops {
                : i one ( __chmod_one ( bx_operand o i ) spec ( bx_has o `R` ) | ( bx_has o `v` ) ( bx_has o `c` ) )
                ? != one 0 { = rc 1 } {}
                = i + i 1
            }
        }
    }
    ^ rc
}

// ── rm ────────────────────────────────────────────────────────────

@ __rm_one s path b recurse b force b verbose → i { ^ ( __rm_asked path recurse force verbose F ) }

@ __rm_asked s path b recurse b force b verbose b ask → i {
    ?? ( fs_lstat path ) {
        F e → {
            ? force { ^ 0 } {}
            ( bx_err_at path ( bx_ioerr e ) )
            ^ 1
        }
        T st → {
            ? ( stat_is_dir st ) {
                ? ! recurse {
                    ( bx_err_at path `Is a directory` )
                    ^ 1
                } {}
                ? && ask ! ( bx_ask ( nurl_str_cat3 `descend into directory '` path `'? ` ) ) { ^ 0 } {}
                : ~ i rc 0
                ?? ( dir_list path ) {
                    T names → {
                        : i n ( vec_len [String] names )
                        : ~ i k 0
                        ~ < k n {
                            : String sub ( path_join path ( bx_at names k ) )
                            : i one ( __rm_asked ( string_data sub ) recurse force verbose ask )
                            ? != one 0 { = rc 1 } {}
                            = k + k 1
                        }
                    }
                    F e2 → {
                        ( bx_err_at path ( bx_ioerr e2 ) )
                        = rc 1
                    }
                }
                ? && ask ! ( bx_ask ( nurl_str_cat3 `remove directory '` path `'? ` ) ) { ^ rc } {}
                ?? ( dir_remove path ) {
                    T _ → {
                        ? verbose {
                            ( nurl_print `removed directory '` )
                            ( nurl_print path )
                            ( nurl_print `'\n` )
                        } {}
                    }
                    F e3 → {
                        ( bx_err_at path ( bx_ioerr e3 ) )
                        = rc 1
                    }
                }
                ^ rc
            } {}
            ? && ask ! ( bx_ask ( nurl_str_cat3 `remove '` path `'? ` ) ) { ^ 0 } {}
            ?? ( file_delete path ) {
                T _ → {
                    ? verbose {
                        ( nurl_print `removed '` )
                        ( nurl_print path )
                        ( nurl_print `'\n` )
                    } {}
                    ^ 0
                }
                F e4 → {
                    ? force { ^ 0 } {}
                    ( bx_err_at path ( bx_ioerr e4 ) )
                    ^ 1
                }
            }
        }
    }
}

@ ap_rm ( Vec String ) argv → i {
    : BxOpts o ( bx_getopt argv 1 `rRfvi` `recursive=r,force=f,verbose=v,interactive=i` )
    : ~ i rc 0
    ? ! ( bx_ok o ) { = rc 1 } {
        : i nops ( bx_operand_count o )
        : b force ( bx_last o `f` `fi` )
        ? == nops 0 {
            ? ! force {
                ( bx_err `missing operand` )
                = rc 1
            } {}
        } {
            : b recurse | ( bx_has o `r` ) ( bx_has o `R` )
            : ~ i i 0
            ~ < i nops {
                : i one ( __rm_asked ( bx_operand o i ) recurse force ( bx_has o `v` ) ( bx_last o `i` `fi` ) )
                ? != one 0 { = rc 1 } {}
                = i + i 1
            }
        }
    }
    ^ rc
}

// ── cp ────────────────────────────────────────────────────────────

: i CP_RECURSE 1
: i CP_PRESERVE 2
: i CP_FORCE 4
: i CP_VERBOSE 8
: i CP_NODEREF 16
: i CP_NOCLOBBER 32
: i CP_LINKS 64
: i CP_ASK 128

@ __cp_verbose s src s dst → v {
    ( nurl_print `'` )
    ( nurl_print src )
    ( nurl_print `' -> '` )
    ( nurl_print dst )
    ( nurl_print `'\n` )
}

@ __cp_preserve s src s dst FileStat st → v {
    ( bx_as src dst st )
    ?? ( fs_set_times dst . st atime . st atime_ns . st mtime . st mtime_ns T ) { T _ → {} F _ → {} }
}

@ __same_said s src s dst → i {
    ( bx_err_at src ( nurl_str_cat3 `and '` dst `' are the same file` ) )
    ^ 1
}

// The bytes of `src` to `dst`; T where it is a new file that has them. What makes way
// for it does so when the copy is whole: it is made beside it. That is, with `force`,
// a file that cannot be opened to write to, and with `apart` any. (So `src` is read
// once: a FIFO has nothing the second time.)
@ __cp_bytes s src s dst b force b apart → !b IoErr {
    : b there ( __is_there dst )
    : b shut && there || apart && force ?? ( fs_stat dst ) {
        T st → && ( stat_is_file st ) ?? ( pfile_open dst PFILE_WRITE ) { T _ → F F _ → T }
        F _ → T
    }
    ? ! shut {
        \ ( fs_copy_file src dst )
        ^ @ !b IoErr { T ! there }
    } {}
    : String beside \ ( fs_tempfile ( string_data ( path_dirname dst ) ) `.cp-` )
    : s tmp ( string_data beside )
    : !v IoErr whole ?? ( fs_copy_file src tmp ) { T _ → ( fs_rename tmp dst ) F e → @ !v IoErr { F e } }
    ?? whole {
        T _ → { ^ @ !b IoErr { T T } }
        F e → {
            ?? ( file_delete tmp ) { T _ → {} F _ → {} }
            ^ @ !b IoErr { F e }
        }
    }
}

// What one command has done so far.
: CpSeen {
    ( HashMap String String ) at  // where the first name of a file with several went: `device:inode`, its copy
    ( HashMap String String ) of  // …and the other way round: such a copy's place (__cp_place), `device:inode`
    ( HashMap String i ) made  // the names it has put something under
    ( Vec FileStat ) above  // the directories it is in, the first one first
    ( HashMap String i ) ours  // `device:inode` of the directories that the copy of this source has made
}

@ __cp_seen → CpSeen { ^ @ CpSeen { ( map_new [String String] ) ( map_new [String String] ) ( map_new [String i] ) ( vec_new [FileStat] ) ( map_new [String i] ) } }

@ __cp_id FileStat st → String {
    : String id ( string_new )
    ( string_push_int id . st dev )
    ( string_push_char id 58 )
    ( string_push_int id . st ino )
    ^ id
}

// `dst` as one name, however it is spelled (`d/x`, `d/./x`): its directory's
// identity and its last part.
@ __cp_place s dst → String {
    : String name ?? ( fs_stat ( string_data ( path_dirname dst ) ) ) { T st → ( __cp_id st ) F _ → ( path_dirname dst ) }
    ( string_push_char name 47 )
    ( string_push_str name ( string_data ( path_basename dst ) ) )
    ^ name
}

// `dst` gets something else in it: where a copy of a file with several names stands
// there, of a tree that this one is laid over, no further name of that file is made a
// link to it.
@ __cp_over inout CpSeen seen s dst → v {
    ? == 0 ( map_len [String String] . seen of ) { ^ } {}
    ?? ( map_remove [String String] . seen of ( __cp_place dst ) \ String k → i { ^ ( hash_string ( string_data k ) ) } \ String a String b → b { ^ ( string_eq a b ) } ) {
        T id → { : ?String _first ( map_remove [String String] . seen at id \ String k → i { ^ ( hash_string ( string_data k ) ) } \ String a String b → b { ^ ( string_eq a b ) } ) }
        F _ → {}
    }
}

// -d, -a: names that shared a file share one again. `dst` as a further name of the copy
// that `st`, what is copied, has by now; none where this is its first.
@ __cp_again s src s dst FileStat st i flags inout CpSeen seen → ?i {
    ? | == 0 & flags CP_LINKS <= . st nlink 1 { ^ @ ?i {} } {}
    ?? ( map_get [String String] . seen at ( __cp_id st ) \ String k → i { ^ ( hash_string ( string_data k ) ) } \ String a String b → b { ^ ( string_eq a b ) } ) {
        T first → {
            : !v IoErr joined ( __ln_one ( string_data first ) dst F T )
            ? ( stat_is_symlink st ) {
                // (macOS's link(2) follows a symlink and names what it leads to, and some
                // file systems give a symlink no second name: it gets a copy, then.)
                : b is ?? joined { T _ → ?? ( fs_lstat dst ) { T now → ( stat_is_symlink now ) F _ → F } F _ → F }
                ? ! is { ^ @ ?i {} } {}
            } { ?? joined { T _ → {} F e → { ^ @ ?i { T ( __cp_fail dst ( bx_ioerr e ) ) } } } }
            ? != 0 & flags CP_VERBOSE { ( __cp_verbose src dst ) } {}
            ^ @ ?i { T 0 }
        }
        F _ → { ^ @ ?i {} }
    }
}

// …and `dst` noted as the first.
@ __cp_first s dst FileStat st i flags inout CpSeen seen → v {
    ? | == 0 & flags CP_LINKS <= . st nlink 1 { ^ } {}
    : String id ( __cp_id st )
    : ?String _of ( map_set [String String] . seen of ( __cp_place dst ) ( string_clone id ) \ String k → i { ^ ( hash_string ( string_data k ) ) } \ String a String b → b { ^ ( string_eq a b ) } )
    : ?String _at ( map_set [String String] . seen at id ( string_from dst ) \ String k → i { ^ ( hash_string ( string_data k ) ) } \ String a String b → b { ^ ( string_eq a b ) } )
}

// Whether this command has put another of its sources under `dst`: two with the
// same last name, and only the second would be left. (Directories are joined.)
// What `rc` says was made is noted.
@ __now_made inout CpSeen seen s dst i rc → i {
    ? == rc 0 { : ?i _before ( map_set [String i] . seen made ( string_from dst ) 1 \ String k → i { ^ ( hash_string ( string_data k ) ) } \ String a String b → b { ^ ( string_eq a b ) } ) } {}
    ^ rc
}

@ __just_made inout CpSeen seen s dst → b {
    : ?i before ( map_get [String i] . seen made ( string_from dst ) \ String k → i { ^ ( hash_string ( string_data k ) ) } \ String a String b → b { ^ ( string_eq a b ) } )
    ? | ?? before { T _ → F F _ → T } ( __is_dir dst ) { ^ F } {}
    ( bx_err_at dst `made by this command just now; not written over` )
    ^ T
}

@ __cp_fail s path s why → i { ( bx_err_at path why ) ^ 1 }

@ __cp_one s src s dst i flags inout CpSeen seen → i {
    : ~ FileStat st ?? ( fs_lstat src ) { T x → x F e → { ^ ( __cp_fail src ( bx_ioerr e ) ) } }
    : b link & ( stat_is_symlink st ) != 0 & flags CP_NODEREF
    // (Else it is what the link leads to that is copied, its mode too.)
    ? & ! link ( stat_is_symlink st ) { = st ?? ( fs_stat src ) { T x → x F e → { ^ ( __cp_fail src ( bx_ioerr e ) ) } } } {}
    // -n: what is there is left alone, silently. (A directory gets what it has not.)
    ? && && != 0 & flags CP_NOCLOBBER ( __is_there dst ) ! && ( stat_is_dir st ) ( __is_dir dst ) { ^ 0 } {}
    ? ( stat_is_dir st ) {
        ? == 0 & flags CP_RECURSE { ^ ( __cp_fail src `omitting directory` ) } {}
        // (A link to a directory above it: that has no end, and two of them in one
        // directory twice as many copies at each step.)
        : ( Vec FileStat ) above . seen above
        ~ up above { ? ( stat_same up st ) { ^ ( __cp_fail src `leads back to a directory it is in; not copied` ) } {} }
        // (Nor into what this copy has made: a link to where it goes has no end
        // either.)
        ? == 0 ( vec_len [FileStat] above ) { = . seen ours ( map_new [String i] ) } {
            ? ( map_contains [String i] . seen ours ( __cp_id st ) \ String k → i { ^ ( hash_string ( string_data k ) ) } \ String a String b → b { ^ ( string_eq a b ) } ) { ^ ( __cp_fail src `leads to the copy that is being made; not copied` ) } {}
        }
        ( vec_push [FileStat] . seen above st )
        : i rc ( __cp_dir src dst st flags seen )
        : ?FileStat _done ( vec_pop [FileStat] . seen above )
        ^ rc
    } {}
    ? && != 0 & flags CP_ASK ( __is_there dst ) { ? ! ( bx_ask ( nurl_str_cat3 `overwrite '` dst `'? ` ) ) { ^ 1 } {} } {}
    ?? ( fs_lstat dst ) {
        T old → {
            ( __cp_over seen dst )
            // (…and through a link it is what that leads to.)
            ? ( stat_is_symlink old ) { ?? ( path_canonical ( path_new dst ) ) { T p → { ( __cp_over seen ( path_str p ) ) } F _ → {} } } {}
        }
        F _ → {}
    }
    ^ ? link ( __cp_link src dst st flags seen ) ( __cp_file src dst st flags seen )
}

// Anything of this name, a link that leads nowhere too.
@ __is_there s path → b { ^ ?? ( fs_lstat path ) { T _ → T F _ → F } }

// A symlink as one, in the place of what is there.
@ __cp_link s src s dst FileStat st i flags inout CpSeen seen → i {
    ? ( bx_same_name src dst ) { ^ ( __same_said src dst ) } {}
    ?? ( fs_lstat dst ) {
        T there → {
            ? ( stat_is_symlink there ) {
                // (Another name of this very link: it is what it is to be. But
                // another link that leads to the same file is not.)
                ? ( stat_same st there ) { ^ 0 } {}
            } { ? ( bx_same_file src dst ) { ^ ( __same_said src dst ) } {} }
        }
        F _ → {}
    }
    ?? ( __cp_again src dst st flags seen ) { T rc → { ^ rc } F _ → {} }
    : String target ?? ( fs_readlink src ) { T x → x F e → { ^ ( __cp_fail src ( bx_ioerr e ) ) } }
    ?? ( __ln_one ( string_data target ) dst T T ) { T _ → {} F e → { ^ ( __cp_fail dst ( bx_ioerr e ) ) } }
    ? != 0 & flags CP_PRESERVE {
        ( bx_give dst . st uid . st gid F )
        ?? ( fs_set_times dst . st atime . st atime_ns . st mtime . st mtime_ns F ) { T _ → {} F _ → {} }
    } {}
    ( __cp_first dst st flags seen )
    ? != 0 & flags CP_VERBOSE { ( __cp_verbose src dst ) } {}
    ^ 0
}

@ __cp_dir s src s dst FileStat st i flags inout CpSeen seen → i {
    // (While files go into it, its owner may do all; nobody else more than in the
    // end.)
    : i mask ( bx_making | 448 ? != 0 & flags CP_PRESERVE 0 ( stat_mode_bits st ) )
    : !v IoErr made ( dir_create dst )
    ( bx_made mask )
    : b new ?? made { T _ → T F _ → F }
    ?? made {
        T _ → {}
        // (One that is there will do, but not what a link leads to.)
        F _ → { ? ! ?? ( fs_lstat dst ) { T old → ( stat_is_dir old ) F _ → F } { ^ ( __cp_fail dst `cannot create directory` ) } {} }
    }
    // (Only by a link can the source lead there.)
    ? & new == 0 & flags CP_NODEREF {
        ?? ( fs_lstat dst ) { T one → { : ?i _before ( map_set [String i] . seen ours ( __cp_id one ) 1 \ String k → i { ^ ( hash_string ( string_data k ) ) } \ String a String b → b { ^ ( string_eq a b ) } ) } F _ → {} }
    } {}
    : ( Vec String ) names ?? ( dir_list src ) { T x → x F e → { ^ ( __cp_fail src ( bx_ioerr e ) ) } }
    : ~ i rc 0
    : ~ i k 0
    ~ < k ( vec_len [String] names ) {
        : String from ( path_join src ( bx_at names k ) )
        : String to ( path_join dst ( bx_at names k ) )
        ? != 0 ( __cp_one ( string_data from ) ( string_data to ) flags seen ) { = rc 1 } {}
        = k + k 1
    }
    ? != 0 & flags CP_PRESERVE { ( __cp_preserve src dst st ) } {
        ? & new != & ( stat_mode_bits st ) 448 448 { ?? ( set_permissions dst & & ( stat_mode_bits st ) 511 ~ mask ) { T _ → {} F _ → {} } } {}
    }
    ? != 0 & flags CP_VERBOSE { ( __cp_verbose src dst ) } {}
    ^ rc
}

@ __cp_file s src s dst FileStat st i flags inout CpSeen seen → i {
    ? ( bx_same_file src dst ) { ^ ( __same_said src dst ) } {}
    // (Of a tree, no FIFO is read, which would wait for a writer, and no device,
    // which may have no end.)
    ? & != 0 & flags CP_RECURSE ! ( stat_is_file st ) { ^ ( __cp_fail src `a device, a FIFO or a socket; not copied` ) } {}
    : ~ b apart F
    ?? ( fs_stat dst ) {
        T old → {
            ? ( stat_is_dir old ) { ^ ( __cp_fail dst `there is a directory of this name` ) } {}
            // -d, -a: the others that share the old file do not get the new bytes.
            = apart & != 0 & flags CP_LINKS > . old nlink 1
        }
        F e → {
            // (A link round in a circle is no file: -f takes its place.)
            : b nowhere ?? e { NotFound → T _ → == 0 & flags CP_FORCE }
            ? && nowhere ( __is_there dst ) { ^ ( __cp_fail dst `not written through a link that leads nowhere` ) } {}
        }
    }
    ?? ( __cp_again src dst st flags seen ) { T rc → { ^ rc } F _ → {} }
    // (A new file is at no time more open than in the end.)
    : i mask ( bx_making ? != 0 & flags CP_PRESERVE 384 ( stat_mode_bits st ) )
    : !b IoErr copied ( __cp_bytes src dst != 0 & flags CP_FORCE apart )
    ( bx_made mask )
    : b new ?? copied { T is_new → is_new F e → { ^ ( __cp_fail dst ( bx_ioerr e ) ) } }
    // (Not where a link led to it: a further name of the link is no further name of the
    // copy, and what it leads to may lie outside of `dst`.)
    ? ?? ( fs_lstat dst ) { T it → ! ( stat_is_symlink it ) F _ → F } { ( __cp_first dst st flags seen ) } {}
    // A new file gets the source's permission bits but for those of the umask, as
    // POSIX has it (setuid is not one), and one that was there keeps its own; -p sets
    // them all, the owner and the times.
    ? != 0 & flags CP_PRESERVE { ( __cp_preserve src dst st ) } {
        ? new { ?? ( set_permissions dst & & ( stat_mode_bits st ) 511 ~ mask ) { T _ → {} F _ → {} } } {}
    }
    ? != 0 & flags CP_VERBOSE { ( __cp_verbose src dst ) } {}
    ^ 0
}

// `cp a b/` and `cp a b c dir` both end at a directory: the destination
// for each source is dir/basename(source).
@ __dest_for s dst s src b into_dir → String {
    ? ! into_dir { ^ ( string_from dst ) } {}
    : String base ( path_basename src )
    // (`d/..` has no name of its own: what is in it goes into `dst`.)
    ? ( bx_streq ( string_data base ) `..` ) { ^ ( string_from dst ) } {}
    : String full ( path_join dst ( string_data base ) )
    ^ full
}

@ __is_dir s p → b {
    ?? ( fs_stat p ) {
        T st → { ^ ( stat_is_dir st ) }
        F _ → { ^ F }
    }
}

@ ap_cp ( Vec String ) argv → i {
    : BxOpts o ( bx_getopt argv 1 `rRapfvdLnPTi` `recursive=r,archive=a,preserve=p,force=f,verbose=v,no-dereference=d,dereference=L,no-clobber=n,no-target-directory=T,interactive=i` )
    : ~ i rc 0
    ? ! ( bx_ok o ) { = rc 1 } {
        : i nops ( bx_operand_count o )
        ? < nops 2 {
            ( bx_err `missing destination file operand` )
            = rc 1
        } {
            : ~ i flags 0
            ? | ( bx_has o `r` ) | ( bx_has o `R` ) ( bx_has o `a` ) { = flags | flags CP_RECURSE } {}
            ? | ( bx_has o `p` ) ( bx_has o `a` ) { = flags | flags CP_PRESERVE } {}
            // A recursive copy keeps symlinks as symlinks unless -L says
            // otherwise: dereferencing turns one link into a second full
            // copy of its target, and a link loop into an infinite one.
            ? | ( bx_has o `d` ) | ( bx_has o `P` ) | ( bx_has o `a` ) != 0 & flags CP_RECURSE { = flags | flags CP_NODEREF } {}
            ? | ( bx_has o `d` ) ( bx_has o `a` ) { = flags | flags CP_LINKS } {}
            ? ( bx_has o `L` ) { = flags & flags ~ CP_NODEREF } {}
            ? ( bx_has o `f` ) { = flags | flags CP_FORCE } {}
            ? ( bx_has o `v` ) { = flags | flags CP_VERBOSE } {}
            ? ( bx_last o `n` `ni` ) { = flags | flags CP_NOCLOBBER } {}
            ? ( bx_last o `i` `ni` ) { = flags | flags CP_ASK } {}
            : s dst ( bx_operand o - nops 1 )
            : b into_dir & ( __is_dir dst ) ! ( bx_has o `T` )
            ? & > nops 2 ! into_dir {
                ( bx_err_at dst `not a directory` )
                = rc 1
            } {
                : ~ i i 0
                : ~ CpSeen seen ( __cp_seen )
                ~ < i - nops 1 {
                    : s src ( bx_operand o i )
                    : String d ( __dest_for dst src into_dir )
                    // (A link that is copied as one is no directory.)
                    : b link && != 0 & flags CP_NODEREF ?? ( fs_lstat src ) { T st → ( stat_is_symlink st ) F _ → F }
                    : i one ? && & ! link != 0 & flags CP_RECURSE && ( __is_dir src ) ( bx_inside ( string_data d ) src ) {
                        ( bx_err_at src ( nurl_str_cat3 `cannot copy a directory into itself, '` ( string_data d ) `'` ) )
                        1
                    } {
                        // (With -n the second of a name is left alone as the first is.)
                        ? && & == 0 & flags CP_NOCLOBBER ( __is_there src ) ( __just_made seen ( string_data d ) ) 1 ( __now_made seen ( string_data d ) ( __cp_one src ( string_data d ) flags seen ) )
                    }
                    ? != one 0 { = rc 1 } {}
                    = i + i 1
                }
            }
        }
    }
    ^ rc
}

// ── mv ────────────────────────────────────────────────────────────

// Whether the link `src` leads to this very name.
@ __leads_to s src s dst → b { ^ ?? ( path_canonical ( path_new src ) ) { T p → ( bx_same_name ( path_str p ) dst ) F _ → F } }

// Whether `src` may be moved to `dst` by copying it there: a directory takes the
// place of an empty one only, which goes for it here, and nothing else that of a
// directory.
@ __mv_may s src s dst b dir → b {
    ^ ?? ( fs_lstat dst ) {
        F _ → T
        T there → ? ( stat_is_dir there ) && dir ?? ( dir_remove dst ) { T _ → T F _ → F } ! dir
    }
}

// EXDEV, the same number on Linux, the BSDs and macOS.
: i ERRNO_XDEV 18

@ __mv_one s src s dst b verbose → i {
    // A rename to another name of the same file does nothing, and one of a link
    // to the only name of the file it leads to leaves a link to itself.
    ?? ( fs_lstat dst ) {
        T there → {
            ?? ( fs_lstat src ) {
                T st → { ? || ( stat_same st there ) && ! ( stat_is_symlink there ) && ( bx_same_file src dst ) || == . there nlink 1 ( __leads_to src dst ) { ^ ( __same_said src dst ) } {} }
                F _ → {}
            }
        }
        F _ → {}
    }
    : b dir ?? ( fs_lstat src ) { T st → ( stat_is_dir st ) F _ → F }
    ? && dir ( bx_inside dst src ) {
        ( bx_err_at src ( nurl_str_cat3 `cannot move a directory into itself, '` dst `'` ) )
        ^ 1
    } {}
    ?? ( fs_rename src dst ) {
        T _ → {
            ? verbose { ( __cp_verbose src dst ) } {}
            ^ 0
        }
        F e → { ? ! && == ( nurl_errno_get ) ERRNO_XDEV ( __mv_may src dst dir ) { ^ ( __cp_fail src ( nurl_str_cat4 `cannot move to '` dst `': ` ( bx_ioerr e ) ) ) } {} }
    }
    // A rename across filesystems is EXDEV; copy then remove is what
    // every mv does about it, and the copy must preserve metadata
    // because a move is not supposed to change the file. What is there, a link or a
    // device perhaps, is not written into: the copy is made beside it, and takes its
    // place when it is whole.
    : ~ CpSeen seen ( __cp_seen )
    : i flags | | | CP_RECURSE CP_PRESERVE CP_NODEREF CP_LINKS
    ? dir { ? != 0 ( __cp_one src dst flags seen ) { ^ 1 } {} } {
        : String beside ?? ( fs_tempfile ( string_data ( path_dirname dst ) ) `.mv-` ) { T name → name F e → { ^ ( __cp_fail dst ( bx_ioerr e ) ) } }
        : s tmp ( string_data beside )
        : ~ b whole == 0 ( __cp_one src tmp flags seen )
        ? whole { ?? ( fs_rename tmp dst ) { T _ → {} F e → { = whole == 0 ( __cp_fail dst ( bx_ioerr e ) ) } } } {}
        ? ! whole { ?? ( file_delete tmp ) { T _ → {} F _ → {} } ^ 1 } {}
    }
    : i r ( __rm_one src T T F )
    ? != r 0 { ^ 1 } {}
    ? verbose { ( __cp_verbose src dst ) } {}
    ^ 0
}

@ ap_mv ( Vec String ) argv → i {
    : BxOpts o ( bx_getopt argv 1 `fvniT` `force=f,verbose=v,no-clobber=n,no-target-directory=T,interactive=i` )
    : ~ i rc 0
    ? ! ( bx_ok o ) { = rc 1 } {
        : i nops ( bx_operand_count o )
        ? < nops 2 {
            ( bx_err `missing destination file operand` )
            = rc 1
        } {
            : s dst ( bx_operand o - nops 1 )
            : b into_dir & ( __is_dir dst ) ! ( bx_has o `T` )
            // (Several into one place that is no directory: only the last would be
            // left.)
            ? & > nops 2 ! into_dir {
                ( bx_err_at dst `not a directory` )
                ^ 1
            } {}
            : ~ CpSeen seen ( __cp_seen )
            : ~ i i 0
            ~ < i - nops 1 {
                : s src ( bx_operand o i )
                : String d ( __dest_for dst src into_dir )
                : ~ b skip F
                // (What is not there cannot be moved, with -n either: that is said below.)
                ? && ( bx_last o `n` `fni` ) && ( __is_there src ) ( __is_there ( string_data d ) ) { = skip T } {}
                ? && ! skip && ( bx_last o `i` `fni` ) && ( __is_there src ) ( __is_there ( string_data d ) ) { ? ! ( bx_ask ( nurl_str_cat3 `overwrite '` ( string_data d ) `'? ` ) ) { = skip T = rc 1 } {} } {}
                ? ! skip {
                    : i one ? && ( __is_there src ) ( __just_made seen ( string_data d ) ) 1 ( __now_made seen ( string_data d ) ( __mv_one src ( string_data d ) ( bx_has o `v` ) ) )
                    ? != one 0 { = rc 1 } {}
                } {}
                = i + i 1
            }
        }
    }
    ^ rc
}

// ── ln ────────────────────────────────────────────────────────────

@ __ln_make s src s at b symbolic → !v IoErr { ^ ? symbolic ( fs_symlink src at ) ( fs_link src at ) }

// A link at `at`. With `force` it takes the place of what is there, which goes
// only when the link is made: it is made beside it, and moved.
@ __ln_one s src s at b symbolic b force → !v IoErr {
    : !v IoErr first ( __ln_make src at symbolic )
    ? | ! force ?? ( fs_lstat at ) { T st → ( stat_is_dir st ) F _ → T } { ^ first } {}
    ?? first { T _ → { ^ @ !v IoErr { T 0 } } F _ → {} }
    : String beside \ ( fs_tempfile ( string_data ( path_dirname at ) ) `.ln-` )
    : s tmp ( string_data beside )
    \ ( file_delete tmp )
    \ ( __ln_make src tmp symbolic )
    : !v IoErr moved ( fs_rename tmp at )
    // (A move onto another name of the same file leaves both.)
    ?? ( file_delete tmp ) { T _ → {} F _ → {} }
    ^ moved
}

@ ap_ln ( Vec String ) argv → i {
    : BxOpts o ( bx_getopt argv 1 `sfvnT` `symbolic=s,force=f,verbose=v,no-target-directory=T,no-dereference=n` )
    : ~ i rc 0
    ? ! ( bx_ok o ) { = rc 1 } {
        : i nops ( bx_operand_count o )
        ? == nops 0 {
            ( bx_err `missing operand` )
            = rc 1
        } {
            // `ln TARGET` links into the current directory.
            : s dst ? > nops 1 ( bx_operand o - nops 1 ) `.`
            // (With -n a link to a directory is a link, and is replaced.)
            : b link && ( bx_has o `n` ) ?? ( fs_lstat dst ) { T st → ( stat_is_symlink st ) F _ → F }
            : b into_dir | == nops 1 & & ( __is_dir dst ) ! link ! ( bx_has o `T` )
            : i last ? > nops 1 - nops 1 nops
            ? & > last 1 ! into_dir {
                ( bx_err_at dst `not a directory` )
                ^ 1
            } {}
            : ~ CpSeen seen ( __cp_seen )
            : ~ i i 0
            ~ < i last {
                : s src ( bx_operand o i )
                : String d ( __dest_for dst src into_dir )
                ? && ( bx_has o `f` ) && ( __is_there ( string_data d ) ) ( bx_same_name src ( string_data d ) ) { = rc ( __same_said src ( string_data d ) ) } {
                    ? ( __just_made seen ( string_data d ) ) { = rc 1 = i + i 1 continue } {}
                    ?? ( __ln_one src ( string_data d ) ( bx_has o `s` ) ( bx_has o `f` ) ) {
                        T _ → { ( __now_made seen ( string_data d ) 0 ) ? ( bx_has o `v` ) { ( __cp_verbose ( string_data d ) src ) } {} }
                        F e → {
                            ( bx_err_at ( string_data d ) ( bx_ioerr e ) )
                            = rc 1
                        }
                    }
                }
                = i + i 1
            }
        }
    }
    ^ rc
}

// ── touch ─────────────────────────────────────────────────────────

@ ap_touch ( Vec String ) argv → i {
    : BxOpts o ( bx_getopt argv 1 `camr:d:t:` `no-create=c,reference=r,date=d` )
    : ~ i rc 0
    ? ! ( bx_ok o ) { = rc 1 } {
        : i nops ( bx_operand_count o )
        ? == nops 0 {
            ( bx_err `missing operand` )
            = rc 1
        } {}
        : ~ i when ( now_seconds )
        : ~ i when_ns 0
        : ~ b have_time F
        ? ( bx_has o `r` ) {
            ?? ( fs_stat ( bx_val o `r` ) ) {
                T st → {
                    = when . st mtime
                    = when_ns . st mtime_ns
                    = have_time T
                }
                F e → {
                    ( bx_err_at ( bx_val o `r` ) ( bx_ioerr e ) )
                    = rc 1
                }
            }
        } {}
        ? ( bx_has o `d` ) {
            ?? ( time_parse_iso ( bx_val o `d` ) ) {
                T secs → { = when secs = when_ns 0 = have_time T }
                F _ → {
                    ( bx_err_at ( bx_val o `d` ) `invalid date` )
                    = rc 1
                }
            }
        } {}
        : b touch_a | ( bx_has o `a` ) ! ( bx_has o `m` )
        : b touch_m | ( bx_has o `m` ) ! ( bx_has o `a` )
        ? == rc 0 {
            : ~ i i 0
            ~ < i nops {
                : s p ( bx_operand o i )
                : ~ b exists F
                : ~ i atime when
                : ~ i atime_ns when_ns
                : ~ i mtime when
                : ~ i mtime_ns when_ns
                ?? ( fs_stat p ) {
                    T st → {
                        = exists T
                        // -a alone leaves mtime where it was, -m alone
                        // leaves atime — so read the current pair first.
                        ? ! touch_a { = atime . st atime = atime_ns . st atime_ns } {}
                        ? ! touch_m { = mtime . st mtime = mtime_ns . st mtime_ns } {}
                    }
                    F _ → {}
                }
                ? ! exists {
                    ? ( bx_has o `c` ) {
                        = i + i 1
                    } {
                        ?? ( file_create p ) {
                            T f → {
                                ( file_close f )
                                = exists T
                            }
                            F e → {
                                ( bx_err_at p ( bx_ioerr e ) )
                                = rc 1
                            }
                        }
                    }
                } {}
                ? exists {
                    ?? ( fs_set_times p atime atime_ns mtime mtime_ns T ) {
                        T _ → {}
                        F e2 → {
                            ( bx_err_at p ( bx_ioerr e2 ) )
                            = rc 1
                        }
                    }
                } {}
                = i + i 1
            }
        } {}
    }
    ^ rc
}

// ── readlink / realpath ───────────────────────────────────────────

@ ap_readlink ( Vec String ) argv → i {
    : BxOpts o ( bx_getopt argv 1 `fnv` `canonicalize=f,no-newline=n,verbose=v` )
    : ~ i rc 0
    ? ! ( bx_ok o ) { = rc 1 } {
        : i nops ( bx_operand_count o )
        ? == nops 0 {
            ( bx_err `missing operand` )
            = rc 1
        } {}
        : ~ i i 0
        ~ < i nops {
            : s p ( bx_operand o i )
            ? ( bx_has o `f` ) {
                : Path pp ( path_new p )
                ?? ( path_canonical pp ) {
                    T c → {
                        ( nurl_print ( path_str c ) )
                        ( nurl_print ? ( bx_has o `n` ) `` `\n` )
                    }
                    F _ → {
                        ? ( bx_has o `v` ) { ( bx_err_at p `No such file or directory` ) } {}
                        = rc 1
                    }
                }
            } {
                ?? ( fs_readlink p ) {
                    T t → {
                        ( nurl_print ( string_data t ) )
                        ( nurl_print ? ( bx_has o `n` ) `` `\n` )
                    }
                    F _ → {
                        ? ( bx_has o `v` ) { ( bx_err_at p `Invalid argument` ) } {}
                        = rc 1
                    }
                }
            }
            = i + i 1
        }
    }
    ^ rc
}

@ ap_realpath ( Vec String ) argv → i {
    : BxOpts o ( bx_getopt argv 1 `s` `` )
    : ~ i rc 0
    ? ! ( bx_ok o ) { = rc 1 } {
        : i nops ( bx_operand_count o )
        ? == nops 0 {
            ( bx_err `missing operand` )
            = rc 1
        } {}
        : ~ i i 0
        ~ < i nops {
            : Path pp ( path_new ( bx_operand o i ) )
            ?? ( path_canonical pp ) {
                T c → {
                    ( nurl_print ( path_str c ) )
                    ( nurl_print `\n` )
                }
                F _ → {
                    ( bx_err_at ( bx_operand o i ) `No such file or directory` )
                    = rc 1
                }
            }
            = i + i 1
        }
    }
    ^ rc
}

// ── truncate ──────────────────────────────────────────────────────

@ ap_truncate ( Vec String ) argv → i {
    : BxOpts o ( bx_getopt argv 1 `s:c` `size=s,no-create=c` )
    : ~ i rc 0
    ? ! ( bx_ok o ) { = rc 1 } {
        ? ! ( bx_has o `s` ) {
            ( bx_err `you must specify a size` )
            = rc 1
        } {
            : i want ( bx_count ( bx_val o `s` ) )
            ? < want 0 {
                ( bx_err_at ( bx_val o `s` ) `invalid size` )
                = rc 1
            } {
                : i nops ( bx_operand_count o )
                : ~ i i 0
                ~ < i nops {
                    : s p ( bx_operand o i )
                    : ~ b exists F
                    ?? ( fs_stat p ) {
                        T _ → { = exists T }
                        F _ → {}
                    }
                    ? & ! exists ! ( bx_has o `c` ) {
                        ?? ( file_create p ) {
                            T f → { ( file_close f ) = exists T }
                            F e → {
                                ( bx_err_at p ( bx_ioerr e ) )
                                = rc 1
                            }
                        }
                    } {}
                    ? exists {
                        ?? ( file_truncate p want ) {
                            T _ → {}
                            F e2 → {
                                ( bx_err_at p ( bx_ioerr e2 ) )
                                = rc 1
                            }
                        }
                    } {}
                    = i + i 1
                }
            }
        }
    }
    ^ rc
}

// ── mktemp ────────────────────────────────────────────────────────

@ ap_mktemp ( Vec String ) argv → i {
    : BxOpts o ( bx_getopt argv 1 `dup:tq` `directory=d,dry-run=u,tmpdir=p,quiet=q` )
    : ~ i rc 0
    ? ! ( bx_ok o ) { = rc 1 } {
        : String dir ? ( bx_has o `p` ) ( string_from ( bx_val o `p` ) ) ( env_var_or `TMPDIR` `/tmp` )
        : ~ String prefix ( string_from `tmp.` )
        ? > ( bx_operand_count o ) 0 {
            // A template's XXXXXX is replaced; anything before it is the
            // prefix, which is all the uniqueness machinery needs.
            : s t ( bx_operand o 0 )
            : i x ( nurl_str_find t `XXX` )
            ( string_clear prefix )
            ( string_push_str prefix ? > x -1 ( nurl_str_slice t 0 x ) t )
        } {}
        ? ( bx_has o `d` ) {
            // mkdir(2) fails if the name exists, so the loop IS the
            // uniqueness test — no window between checking and creating.
            : ~ i attempt 0
            : ~ b made F
            ~ & ! made < attempt 200 {
                : String cand ( string_clone dir )
                ( string_push_char cand 47 )
                ( string_append cand prefix )
                ( string_push_int cand + * ( now_ms ) 1000 + attempt * # i ( getpid ) 7 )
                ?? ( dir_create ( string_data cand ) ) {
                    T _ → {
                        ( nurl_print ( string_data cand ) )
                        ( nurl_print `\n` )
                        = made T
                    }
                    F _ → {}
                }
                = attempt + attempt 1
            }
            ? ! made {
                ? ! ( bx_has o `q` ) { ( bx_err `failed to create directory` ) } {}
                = rc 1
            } {}
        } {
            ?? ( fs_tempfile ( string_data dir ) ( string_data prefix ) ) {
                T p → {
                    ? ( bx_has o `u` ) {
                        ?? ( file_delete ( string_data p ) ) { T _ → {} F _ → {} }
                    } {}
                    ( nurl_print ( string_data p ) )
                    ( nurl_print `\n` )
                }
                F e → {
                    ? ! ( bx_has o `q` ) { ( bx_err ( bx_ioerr e ) ) } {}
                    = rc 1
                }
            }
        }
    }
    ^ rc
}
