// oslib.nu — the os and io libraries.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/rc.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/process.nu`
$ `value.nu`
$ `number.nu`
$ `file.nu`
$ `vm.nu`

// The three values a failed system call gives: nil, a message, a number.
@ __io_fail inout Vm vm String what IoErr e → !Ret Value {
    : String m ( string_clone what )
    ? > ( string_len m ) 0 { ( string_push_str m `: ` ) } {}
    ( string_push_str m ?? e {
        NotFound → `No such file or directory`
        PermissionDenied → `Permission denied`
        AlreadyExists → `File exists`
        Interrupted → `Interrupted system call`
        UnexpectedEof → `Unexpected end of file`
        _ → `Bad file descriptor`
    } )
    ( push_ret vm @ Value { Nil } )
    ( push_ret vm ( str_of m ) )
    ( push_ret vm @ Value { Int ?? e { NotFound → 2 PermissionDenied → 13 AlreadyExists → 17 Interrupted → 4 _ → 9 } } )
    ^ ( many )
}

@ __done inout Vm vm String what ! v IoErr r → !Ret Value {
    ?? r {
        T _x → { ^ ( yes_no T ) }
        F e → { ^ ( __io_fail vm what e ) }
    }
}

// ── os ──────────────────────────────────────────────────────────────

@ os_lib inout Vm vm Coroutine co Fn fn i b i n → !Ret Value {
    ?? fn {
        OsClock → { ^ ( flt_ret / # f - ( monotonic_ns ) . vm born 1000000000.0 ) }
        OsTime → { ^ ( __os_time vm co b n ) }
        OsDate → { ^ ( __os_date vm co b n ) }
        OsDifftime → { ^ ( flt_ret # f - \ ( arg_int vm co b n 1 ) \ ( arg_int vm co b n 2 ) ) }
        OsGetenv → {
            : ( Rc LStr ) x \ ( arg_str vm co b n 1 )
            : s v ( getenv ( string_data . ( rc_get [LStr] x ) text ) )
            ? == v 0 { ^ ( one @ Value { Nil } ) } {}
            ^ ( str_ret ( string_from v ) )
        }
        OsExit → {
            : ~ i code 0
            ?? ( arg co b n 1 ) {
                Bool x → { = code ? x 0 1 }
                Nil → {}
                _ → { = code \ ( arg_int vm co b n 1 ) }
            }
            ? ( truthy ( arg co b n 2 ) ) { ( close_state vm ) } {
                ( flush_files vm )
                ( flush )
            }
            ( nurl_exit code )
            ^ ( none )
        }
        OsRemove → {
            : ( Rc LStr ) x \ ( arg_str vm co b n 1 )
            : String path . ( rc_get [LStr] x ) text
            : s p ( string_data path )
            ?? ( fs_lstat p ) {
                F e → { ^ ( __io_fail vm path e ) }
                T st → { ^ ( __done vm path ? ( stat_is_dir st ) ( dir_remove p ) ( file_delete p ) ) }
            }
        }
        OsRename → {
            : ( Rc LStr ) x \ ( arg_str vm co b n 1 )
            : ( Rc LStr ) y \ ( arg_str vm co b n 2 )
            : String from . ( rc_get [LStr] x ) text
            ^ ( __done vm from ( fs_rename ( string_data from ) ( string_data . ( rc_get [LStr] y ) text ) ) )
        }
        OsTmpname → {
            ?? ( fs_tempfile `` `lua_` ) {
                T p → { ^ ( str_ret p ) }
                F _e → { ^ ( fail [Ret] co `unable to generate a unique filename` ) }
            }
        }
        OsSetlocale → {
            ? ! ( is_nil ( arg co b n 1 ) ) {
                : ( Rc LStr ) x \ ( arg_str vm co b n 1 )
                : s w ( string_data . ( rc_get [LStr] x ) text )
                ? ! | | == 0 ( nurl_str_len w ) != 0 ( nurl_str_eq w `C` ) != 0 ( nurl_str_eq w `POSIX` ) { ^ ( one @ Value { Nil } ) } {}
            } {}
            ^ ( str_ret ( string_from `C` ) )
        }
        OsExecute → {
            ? ( is_nil ( arg co b n 1 ) ) { ^ ( yes_no T ) } {}
            : ( Rc LStr ) x \ ( arg_str vm co b n 1 )
            ( flush_files vm )
            ( flush )
            : ( Vec String ) argv ( vec_new [String] )
            ( vec_push [String] argv ( string_from `/bin/sh` ) )
            ( vec_push [String] argv ( string_from `-c` ) )
            // (AGORA-1801: a command that a signal ended has no code of its
            // own here; a shell around it gives one.)
            ( vec_push [String] argv ( string_from `/bin/sh -c "$1"; exit $?` ) )
            ( vec_push [String] argv ( string_from `sh` ) )
            ( vec_push [String] argv ( string_clone . ( rc_get [LStr] x ) text ) )
            ^ ( __exit_values vm ( process_run_inherit argv 0 ) )
        }
        _ → { ^ ( io_lib vm co fn b n ) }
    }
}

// How a command ended, as os.execute and the close of a pipe tell it.
@ __exit_values inout Vm vm i code → !Ret Value {
    ? == code 0 { ( push_ret vm @ Value { Bool T } ) } { ( push_ret vm @ Value { Nil } ) }
    ? & > code 128 < code 160 {
        ( push_ret vm ( str_lit `signal` ) )
        ( push_ret vm @ Value { Int - code 128 } )
    } {
        ( push_ret vm ( str_lit `exit` ) )
        ( push_ret vm @ Value { Int code } )
    }
    ^ ( many )
}

@ __date_field inout Vm vm Coroutine co Value t s key i least i other → !i Value {
    : Value k ( str_lit key )
    : Value v \ ( get_index vm co t k )
    ? ( is_nil v ) {
        ? == other -1 {
            : String m ( string_from `field '` )
            ( string_push_str m key )
            ( string_push_str m `' missing in date table` )
            ^ ( fail_str [i] co m )
        } {}
        ^ @ !i Value { T other }
    } {}
    ?? ( to_int v ) {
        F → {
            : String m ( string_from `field '` )
            ( string_push_str m key )
            ( string_push_str m `' is not an integer` )
            ^ ( fail_str [i] co m )
        }
        T x → {
            : i shifted - x least
            ? | > shifted 2147483647 < shifted -2147483648 {
                : String m ( string_from `field '` )
                ( string_push_str m key )
                ( string_push_str m `' is out-of-bound` )
                ^ ( fail_str [i] co m )
            } {}
            ^ @ !i Value { T x }
        }
    }
}

// The seconds a calendar reading in local time stands for, fields out of
// range carried over.
@ __mktime i y i mo i d i ho i mi i se → i {
    : i m0 - mo 1
    : i yy + y ( int_div m0 12 )
    : i mm + 1 ( int_mod m0 12 )
    : i base ( time_to_unix @ Time { yy mm 1 0 0 0 0 0 } )
    : i utc + + + + base * - d 1 86400 * ho 3600 * mi 60 se
    : i guess - utc ( tz_offset utc )
    ^ - utc ( tz_offset guess )
}

@ __set_date Table t Time x i secs → v {
    ( tab_set t ( str_lit `year` ) @ Value { Int . x year } )
    ( tab_set t ( str_lit `month` ) @ Value { Int . x month } )
    ( tab_set t ( str_lit `day` ) @ Value { Int . x day } )
    ( tab_set t ( str_lit `hour` ) @ Value { Int . x hour } )
    ( tab_set t ( str_lit `min` ) @ Value { Int . x min } )
    ( tab_set t ( str_lit `sec` ) @ Value { Int . x sec } )
    ( tab_set t ( str_lit `yday` ) @ Value { Int ( time_yday x ) } )
    ( tab_set t ( str_lit `wday` ) @ Value { Int + . x wday 1 } )
    ( tab_set t ( str_lit `isdst` ) @ Value { Bool F } )
}

@ __os_time inout Vm vm Coroutine co i b i n → !Ret Value {
    ? ( is_nil ( arg co b n 1 ) ) { ^ ( int_ret ( now_seconds ) ) } {}
    : ( Rc Table ) t \ ( arg_tab vm co b n 1 )
    : Value tv @ Value { Tab ( rc_clone [Table] t ) }
    : i y \ ( __date_field vm co tv `year` 1900 -1 )
    : i mo \ ( __date_field vm co tv `month` 1 -1 )
    : i d \ ( __date_field vm co tv `day` 0 -1 )
    : i ho \ ( __date_field vm co tv `hour` 0 12 )
    : i mi \ ( __date_field vm co tv `min` 0 0 )
    : i se \ ( __date_field vm co tv `sec` 0 0 )
    : i secs ( __mktime y mo d ho mi se )
    : Time x ( time_local secs )
    ? > . x year + 1900 2147483647 {
        ^ ( fail [Ret] co `time result cannot be represented in this installation` )
    } {}
    ( __set_date ( rc_get [Table] t ) x secs )
    ^ ( int_ret secs )
}

@ __two String o i v i pad → v {
    ? < v 10 { ( string_push_char o pad ) } {}
    ( string_push_int o v )
}

@ __month_name i m → s {
    ^ ? == m 1 `January` ? == m 2 `February` ? == m 3 `March` ? == m 4 `April` ? == m 5 `May` ? == m 6 `June` ? == m 7 `July` ? == m 8 `August` ? == m 9 `September` ? == m 10 `October` ? == m 11 `November` `December`
}

@ __day_name i d → s {
    ^ ? == d 0 `Sunday` ? == d 1 `Monday` ? == d 2 `Tuesday` ? == d 3 `Wednesday` ? == d 4 `Thursday` ? == d 5 `Friday` `Saturday`
}

@ __short String o s name → v { ( string_push_window o ( slice_of_str name ) 0 3 ) }

// The week of the year when weeks begin on day `first`.
@ __week Time x i first → i {
    : i yday - ( time_yday x ) 1
    ^ / - + yday 7 ( int_mod - . x wday first 7 ) 7
}

// The ISO 8601 year and week.
@ __iso_week Time x → Decoded {
    : i yday - ( time_yday x ) 1
    : i wday ( int_mod - . x wday 1 7 )
    : i w / + - yday wday 10 7
    ? < w 1 {
        : Time y ( time_from_unix ( time_to_unix @ Time { - . x year 1 12 31 0 0 0 0 0 } ) )
        ^ ( __iso_week y )
    } {}
    ? == w 53 {
        : Time y ( time_from_unix ( time_to_unix @ Time { + . x year 1 1 1 0 0 0 0 0 } ) )
        ? & >= . y wday 1 <= . y wday 4 { ^ @ Decoded { + . x year 1 1 } } {}
    } {}
    ^ @ Decoded { . x year w }
}

// One conversion of os.date in the C locale: F for one that is none.
@ __strftime String o Time x i c b utc i secs → b {
    ? == c 97 { ( __short o ( __day_name . x wday ) ) ^ T } {}
    ? == c 65 { ( string_push_str o ( __day_name . x wday ) ) ^ T } {}
    ? | == c 98 == c 104 { ( __short o ( __month_name . x month ) ) ^ T } {}
    ? == c 66 { ( string_push_str o ( __month_name . x month ) ) ^ T } {}
    ? == c 99 {
        ( __short o ( __day_name . x wday ) ) ( string_push_char o 32 )
        ( __short o ( __month_name . x month ) ) ( string_push_char o 32 )
        ( __two o . x day 32 ) ( string_push_char o 32 )
        : b _t ( __strftime o x 84 utc secs )
        ( string_push_char o 32 ) ( string_push_int o . x year )
        ^ T
    } {}
    ? == c 67 { ( __two o / . x year 100 48 ) ^ T } {}
    ? == c 100 { ( __two o . x day 48 ) ^ T } {}
    ? == c 101 { ( __two o . x day 32 ) ^ T } {}
    ? | == c 68 == c 120 {
        ( __two o . x month 48 ) ( string_push_char o 47 ) ( __two o . x day 48 ) ( string_push_char o 47 )
        ( __two o ( int_mod . x year 100 ) 48 )
        ^ T
    } {}
    ? == c 70 {
        ( string_push_int o . x year ) ( string_push_char o 45 ) ( __two o . x month 48 ) ( string_push_char o 45 )
        ( __two o . x day 48 )
        ^ T
    } {}
    ? == c 71 { ( string_push_int o . ( __iso_week x ) cp ) ^ T } {}
    ? == c 103 { ( __two o ( int_mod . ( __iso_week x ) cp 100 ) 48 ) ^ T } {}
    ? == c 86 { ( __two o . ( __iso_week x ) len 48 ) ^ T } {}
    ? == c 72 { ( __two o . x hour 48 ) ^ T } {}
    ? == c 73 { ( __two o + 1 ( int_mod - . x hour 1 12 ) 48 ) ^ T } {}
    ? == c 106 {
        : i d ( time_yday x )
        ? < d 100 { ( string_push_char o 48 ) } {}
        ( __two o d 48 )
        ^ T
    } {}
    ? == c 109 { ( __two o . x month 48 ) ^ T } {}
    ? == c 77 { ( __two o . x min 48 ) ^ T } {}
    ? == c 110 { ( string_push_char o 10 ) ^ T } {}
    ? == c 112 { ( string_push_str o ? < . x hour 12 `AM` `PM` ) ^ T } {}
    ? == c 114 {
        : b _a ( __strftime o x 73 utc secs )
        ( string_push_char o 58 ) ( __two o . x min 48 ) ( string_push_char o 58 ) ( __two o . x sec 48 )
        ( string_push_char o 32 )
        ^ ( __strftime o x 112 utc secs )
    } {}
    ? == c 82 { ( __two o . x hour 48 ) ( string_push_char o 58 ) ( __two o . x min 48 ) ^ T } {}
    ? == c 83 { ( __two o . x sec 48 ) ^ T } {}
    ? == c 115 { ( string_push_int o secs ) ^ T } {}
    ? == c 116 { ( string_push_char o 9 ) ^ T } {}
    ? | == c 84 == c 88 {
        ( __two o . x hour 48 ) ( string_push_char o 58 ) ( __two o . x min 48 ) ( string_push_char o 58 )
        ( __two o . x sec 48 )
        ^ T
    } {}
    ? == c 117 { ( string_push_int o ? == . x wday 0 7 . x wday ) ^ T } {}
    ? == c 119 { ( string_push_int o . x wday ) ^ T } {}
    ? == c 85 { ( __two o ( __week x 0 ) 48 ) ^ T } {}
    ? == c 87 { ( __two o ( __week x 1 ) 48 ) ^ T } {}
    ? == c 121 { ( __two o ( int_mod . x year 100 ) 48 ) ^ T } {}
    ? == c 89 { ( string_push_int o . x year ) ^ T } {}
    ? == c 122 {
        : i off ? utc 0 ( tz_offset secs )
        : i a ? < off 0 - 0 off off
        ( string_push_char o ? < off 0 45 43 )
        ( __two o / a 3600 48 )
        ( __two o ( int_mod / a 60 60 ) 48 )
        ^ T
    } {}
    ? == c 90 {
        ? utc { ( string_push_str o `GMT` ) } {
            ?? ( tz_name secs ) { T z → { ( string_append o z ) } F → { ( string_push_str o `UTC` ) } }
        }
        ^ T
    } {}
    ? == c 37 { ( string_push_char o 37 ) ^ T } {}
    ^ F
}

@ __os_date inout Vm vm Coroutine co i b i n → !Ret Value {
    : ~ String f ( string_from `%c` )
    ? ! ( is_nil ( arg co b n 1 ) ) {
        : ( Rc LStr ) x \ ( arg_str vm co b n 1 )
        = f ( string_clone . ( rc_get [LStr] x ) text )
    } {}
    : i secs \ ( opt_int vm co b n 2 ( now_seconds ) )
    : ( Slice u ) t ( string_bytes f )
    : i len ( slice_len [u] t )
    : ~ i k 0
    : ~ b utc F
    ? == ( slice_byte t 0 ) 33 { = utc T = k 1 } {}
    ? | > secs 67767976233532799 < secs -67768040609740800 {
        ^ ( fail [Ret] co `date result cannot be represented in this installation` )
    } {}
    : Time x ? utc ( time_from_unix secs ) ( time_local secs )
    ? & == ( slice_byte t k ) 42 == ( slice_byte t + k 1 ) 116 {
        : ( Rc Table ) r ( tab_new 0 9 )
        ( __set_date ( rc_get [Table] r ) x secs )
        ^ ( one @ Value { Tab r } )
    } {}
    : String o ( string_new )
    ~ < k len {
        : i c ( slice_byte t k )
        ? != c 37 { ( string_push_char o c ) = k + k 1 continue } {}
        : ~ i d ( slice_byte t + k 1 )
        : ~ i width 2
        // E and O ask for a locale's own form, which C's locale has not.
        ? | == d 69 == d 79 {
            : i e ( slice_byte t + k 2 )
            : String valid ( string_from ? == d 69 `cCxXyY` `deHImMSuUVwWy` )
            : String es ( string_new )
            ( string_push_char es e )
            ? & != e 0 ( string_contains valid ( string_data es ) ) { = d e = width 3 } { = d 0 }
        } {}
        ? ! ( __strftime o x d utc secs ) {
            : String m ( string_from `invalid conversion specifier '%` )
            ( string_push_window m t + k 1 ? < - len k 3 - - len k 1 2 )
            ( string_push_char m 39 )
            ^ ( arg_error [Ret] vm co 1 ( string_data m ) )
        } {}
        = k + k width
    }
    ^ ( str_ret o )
}

// ── io ──────────────────────────────────────────────────────────────

@ new_file inout Vm vm sink OpenFile o → Value {
    : i id ( vec_len [( Rc OpenFile )] . vm files )
    : ( Rc LuaFile ) h ( rc_new [LuaFile] @ LuaFile { id } )
    ( vec_push [( Weak LuaFile )] . vm handles ( rc_downgrade [LuaFile] h ) )
    ( vec_push [( Rc OpenFile )] . vm files ( rc_new [OpenFile] o ) )
    ^ @ Value { FileV h }
}

@ __file_of Vm vm ( Rc LuaFile ) h → ( Rc OpenFile ) {
    ^ ( rc_clone [OpenFile] ( vec_at [( Rc OpenFile )] . vm files . ( rc_get [LuaFile] h ) id ) )
}

@ flush_files inout Vm vm → v {
    ~ h . vm files {
        : ~ OpenFile o ( rc_take [OpenFile] h )
        ? == . o kind FK_PIPE_WRITE { : i _c ( __close_pipe o ) } { : !v IoErr _r ( of_flush o ) }
        ( rc_restore [OpenFile] h o )
    }
}

// A line of the standard input without its newline, and all that is left
// of it.
@ stdin_line inout Vm vm → ?String {
    : ( Rc OpenFile ) h ( rc_clone [OpenFile] ( vec_at [( Rc OpenFile )] . vm files 0 ) )
    : ~ OpenFile o ( rc_take [OpenFile] h )
    : String t ( string_new )
    : !b IoErr r ( of_read_line o F t )
    ( rc_restore [OpenFile] h o )
    ?? r {
        T some → { ? some { ^ @ ?String { T t } } {} }
        F _e → {}
    }
    ^ @ ?String { F }
}

@ stdin_rest inout Vm vm → String {
    : ( Rc OpenFile ) h ( rc_clone [OpenFile] ( vec_at [( Rc OpenFile )] . vm files 0 ) )
    : ~ OpenFile o ( rc_take [OpenFile] h )
    : String t ( string_new )
    : ~ b more T
    ~ more { = more ?? ( of_read_line o T t ) { T some → some F _e → F } }
    ( rc_restore [OpenFile] h o )
    ^ t
}

// Close the pending variables of the main coroutine and finalize what is
// left; then what is buffered goes out.
@ close_state inout Vm vm → v {
    : ( Rc Coroutine ) h ( rc_clone [Coroutine] ( vec_at [( Rc Coroutine )] . vm running 0 ) )
    ?? ( close_coroutine vm h @ Value { Nil } ) { T _x → {} F _x → {} }
    : Coroutine co ( rc_get [Coroutine] h )
    ( co_put co CO_STATUS ST_RUNNING )
    ( co_put co CO_NNY 1 )
    ( vec_put [i] . vm opts VO_CLOSING 1 )
    ( finalize_all vm co )
    ( flush_files vm )
    ( flush )
}

// Files whose Lua value is gone are closed.
@ sweep_files inout Vm vm → v {
    : ~ i k 3
    ~ < k ( vec_len [( Rc OpenFile )] . vm files ) {
        ?? ( weak_upgrade [LuaFile] ( vec_at [( Weak LuaFile )] . vm handles k ) ) {
            T _h → {}
            F → {
                : ( Rc OpenFile ) h ( rc_clone [OpenFile] ( vec_at [( Rc OpenFile )] . vm files k ) )
                ? != FK_CLOSED . ( rc_get [OpenFile] h ) kind { : !v IoErr _r ( __close_file h ) } {}
            }
        }
        = k + k 1
    }
}

@ __close_file ( Rc OpenFile ) h → !v IoErr {
    : ~ OpenFile o ( rc_take [OpenFile] h )
    ? == . o kind FK_PIPE_READ {
        : i _c ( __end_command o )
        ( rc_restore [OpenFile] h o )
        ^ @ !v IoErr { T 0 }
    } {}
    : !v IoErr r ( of_flush o )
    = . o kind FK_CLOSED
    = . o f @ ?PFile { F }
    ( vec_clear [u] . o rbuf )
    ( rc_restore [OpenFile] h o )
    ^ r
}

// Wait for the command whose output was read: its exit code.
@ __end_command inout OpenFile o → i {
    = . o kind FK_CLOSED
    ( vec_clear [u] . o rbuf )
    : ?ProcChild was . o child
    = . o child @ ?ProcChild { F }
    ?? was {
        F → { ^ 0 }
        T p → {
            // (AGORA-1801: a child's output cannot be closed by itself. What
            // it still writes is read away; one that goes on and on is told
            // that nobody reads.)
            : ~ i rest 0
            ~ T {
                ?? ( proc_read_chunk p BLOCK ) {
                    F _e → { break }
                    T got → {
                        ? == 0 ( vec_len [u] got ) { break } {}
                        = rest + rest ( vec_len [u] got )
                    }
                }
                ? > rest 65536 { : i _k ( proc_kill p 13 ) break } {}
            }
            ^ ( proc_wait p )
        }
    }
}

// Run the command a written pipe fed: its exit code.
@ __close_pipe inout OpenFile o → i {
    : ( Vec s ) args ( vec_new [s] )
    ( vec_push [s] args `-c` )
    ( vec_push [s] args ( string_data . o cmd ) )
    = . o kind FK_CLOSED
    ( flush )
    ?? ( process_spawn `/bin/sh` args ) {
        F _e → { ^ 127 }
        T p → {
            : i _n ( proc_write_bytes p . o wbuf )
            ( proc_close_stdin p )
            ~ T {
                ?? ( proc_read_chunk p BLOCK ) {
                    T got → { ? == 0 ( vec_len [u] got ) { break } {} ( write_bytes got ) }
                    F _e → { break }
                }
            }
            ^ ( proc_wait p )
        }
    }
}

@ __arg_file Vm vm Coroutine co i b i n → !( Rc OpenFile ) Value {
    ?? ( arg co b n 1 ) {
        FileV h → {
            : ( Rc OpenFile ) o ( __file_of vm h )
            ? == FK_CLOSED . ( rc_get [OpenFile] o ) kind { ^ ( fail [( Rc OpenFile )] co `attempt to use a closed file` ) } {}
            ^ @ !( Rc OpenFile ) Value { T o }
        }
        _ → { ^ ( arg_type_error [( Rc OpenFile )] vm co b n 1 `FILE*` ) }
    }
}

@ __std_file Vm vm Coroutine co b input → !( Rc OpenFile ) Value {
    : Value f ( mem_dup ? input . vm input . vm output )
    ?? f {
        FileV h → {
            : ( Rc OpenFile ) o ( __file_of vm h )
            ? == FK_CLOSED . ( rc_get [OpenFile] o ) kind {
                ^ ( fail [( Rc OpenFile )] co ? input `default input file is closed` `default output file is closed` )
            } {}
            ^ @ !( Rc OpenFile ) Value { T o }
        }
        _ → { ^ ( fail [( Rc OpenFile )] co `no default file` ) }
    }
}

@ __write_all inout Vm vm Coroutine co i b i n i from ( Rc OpenFile ) h Value self → !Ret Value {
    : ~ i k from
    ~ <= k n {
        : ( Rc LStr ) x \ ( arg_str vm co b n k )
        : ~ OpenFile o ( rc_take [OpenFile] h )
        : !v IoErr r ( of_write o ( text_of x ) )
        ( rc_restore [OpenFile] h o )
        ?? r {
            T _x → {}
            F e → { ^ ( __io_fail vm ( string_new ) e ) }
        }
        = k + k 1
    }
    ^ ( one ( mem_dup self ) )
}

// A numeral at the file's position, as `read("n")` takes one: up to 200
// characters that may belong to it.
@ __read_number inout OpenFile o → !Value IoErr {
    ~ ( ch_space \ ( of_peek o ) ) { ( of_skip o ) }
    : String t ( string_new )
    : ~ i c \ ( of_peek o )
    ? | == c 43 == c 45 { ( string_push_char t c ) ( of_skip o ) = c \ ( of_peek o ) } {}
    : ~ b hex F
    : ~ i count 0
    ? == c 48 {
        ( string_push_char t c )
        ( of_skip o )
        = count 1
        = c \ ( of_peek o )
        ? | == c 120 == c 88 { ( string_push_char t c ) ( of_skip o ) = hex T = count 0 } {}
    } {}
    = count + count \ ( __read_digits o t hex )
    ? == \ ( of_peek o ) 46 {
        ( string_push_char t 46 )
        ( of_skip o )
        = count + count \ ( __read_digits o t hex )
    } {}
    ? > count 0 {
        = c \ ( of_peek o )
        ? & > c 0 == | c 32 ? hex 112 101 {
            ( string_push_char t c )
            ( of_skip o )
            = c \ ( of_peek o )
            ? | == c 43 == c 45 { ( string_push_char t c ) ( of_skip o ) } {}
            : i _d \ ( __read_digits o t F )
        } {}
    } {}
    ? > ( string_len t ) 200 { ^ @ !Value IoErr { T @ Value { Nil } } } {}
    ?? ( parse_num ( string_bytes t ) ) {
        NoNum → { ^ @ !Value IoErr { T @ Value { Nil } } }
        IntNum x → { ^ @ !Value IoErr { T @ Value { Int x } } }
        FltNum x → { ^ @ !Value IoErr { T @ Value { Num x } } }
    }
}

@ __read_digits inout OpenFile o String t b hex → !i IoErr {
    : ~ i n 0
    ~ < ( string_len t ) 201 {
        : i c \ ( of_peek o )
        ? | < c 0 ! ? hex >= ( hex_val c ) 0 ( ch_digit c ) { break } {}
        ( string_push_char t c )
        ( of_skip o )
        = n + n 1
    }
    ^ @ !i IoErr { T n }
}

@ __bad_format [A] Vm vm Coroutine co i k → !A Value { ^ ( arg_error [A] vm co k `invalid format` ) }

// One value read as a format says; nil at the end of the file.
@ __read_one inout OpenFile o Value fmt → !Value IoErr {
    ?? fmt {
        Int count → {
            ? == count 0 { ^ @ !Value IoErr { T ? < \ ( of_peek o ) 0 @ Value { Nil } ( str_lit `` ) } } {}
            : String t ( string_new )
            : i got \ ( of_read o count t )
            ^ @ !Value IoErr { T ? == got 0 @ Value { Nil } ( str_of t ) }
        }
        Str x → {
            : String f . ( rc_get [LStr] x ) text
            : i c ( string_get f ? == ( string_get f 0 ) 42 1 0 )
            ? == c 110 { ^ ( __read_number o ) } {}
            : String t ( string_new )
            ? == c 97 {
                : i _n \ ( of_read o 0x7FFFFFFFFFFFFFFF t )
                ^ @ !Value IoErr { T ( str_of t ) }
            } {}
            : b any \ ( of_read_line o == c 76 t )
            ^ @ !Value IoErr { T ? any ( str_of t ) @ Value { Nil } }
        }
        _ → { ^ @ !Value IoErr { T @ Value { Nil } } }
    }
}

// The formats, arguments `from` to n, checked: a count is an integer, any
// other format is a string of a known letter.
@ __formats Vm vm Coroutine co i b i n i from → !( Vec Value ) Value {
    : ( Vec Value ) out ( vec_new [Value] )
    : ~ i k from
    ~ <= k n {
        : Value v ( arg co b n k )
        ?? v {
            Int _x → { ( vec_push [Value] out ( mem_dup v ) ) }
            Num _x → { ( vec_push [Value] out @ Value { Int \ ( arg_int vm co b n k ) } ) }
            _ → {
                : ( Rc LStr ) x \ ( arg_str vm co b n k )
                : String f . ( rc_get [LStr] x ) text
                : i c ( string_get f ? == ( string_get f 0 ) 42 1 0 )
                ? ! | | == c 110 == c 97 | == c 108 == c 76 { ^ ( __bad_format [( Vec Value )] vm co k ) } {}
                ( vec_push [Value] out @ Value { Str x } )
            }
        }
        = k + k 1
    }
    ? > ( vec_len [Value] out ) 0 {} { ( vec_push [Value] out ( str_lit `l` ) ) }
    ^ @ !( Vec Value ) Value { T out }
}

@ __read_all inout Vm vm ( Rc OpenFile ) h ( Vec Value ) fmts → !v IoErr {
    ~ fmt fmts {
        : ~ OpenFile o ( rc_take [OpenFile] h )
        : !Value IoErr r ( __read_one o fmt )
        ( rc_restore [OpenFile] h o )
        // (AGORA-1439: a `\` over the binding would release it twice.)
        ?? r {
            T v → {
                : b end ( is_nil v )
                ( push_ret vm v )
                ? end { ^ @ !v IoErr { T 0 } } {}
            }
            F e → { ^ @ !v IoErr { F e } }
        }
    }
    ^ @ !v IoErr { T 0 }
}

@ __read_ret inout Vm vm ( Rc OpenFile ) h ( Vec Value ) fmts → !Ret Value {
    ?? ( __read_all vm h fmts ) {
        T _x → { ^ ( many ) }
        F e → {
            ( vec_clear [Value] . vm rets )
            ^ ( __io_fail vm ( string_new ) e )
        }
    }
}

@ __lines_iter Value file ( Vec Value ) fmts b close → Value {
    : ( Vec Value ) ups ( vec_new [Value] )
    ( vec_push [Value] ups ( mem_dup file ) )
    ( vec_push [Value] ups @ Value { Bool close } )
    ~ x fmts { ( vec_push [Value] ups x ) }
    ^ @ Value { NatC ( rc_new [NatClosure] @ NatClosure { @ Fn { IoLinesIter } ups } ) }
}

@ __lines_next inout Vm vm Coroutine co i b → !Ret Value {
    : ( Vec Value ) fmts ( vec_new [Value] )
    ?? ( slot co - b 1 ) {
        NatC c → {
            : ( Vec Value ) ups . ( rc_get [NatClosure] c ) ups
            : ~ i k 2
            ~ < k ( vec_len [Value] ups ) { ( vec_push [Value] fmts ( mem_dup ( vec_at [Value] ups k ) ) ) = k + k 1 }
        }
        _ → {}
    }
    ?? ( upvalue co b 0 ) {
        FileV fh → {
            : ( Rc OpenFile ) h ( __file_of vm fh )
            ? == FK_CLOSED . ( rc_get [OpenFile] h ) kind { ^ ( fail [Ret] co `file is already closed` ) } {}
            ?? ( __read_all vm h fmts ) {
                T _x → {}
                F _e → { ^ ( fail [Ret] co `Bad file descriptor` ) }
            }
            ? ( is_nil ( vec_at [Value] . vm rets 0 ) ) {
                ? ( truthy ( upvalue co b 1 ) ) { : !v IoErr _r ( __close_file h ) } {}
            } {}
            ^ ( many )
        }
        _ → { ^ ( none ) }
    }
}

@ __close_value inout Vm vm Coroutine co ( Rc OpenFile ) h → !Ret Value {
    : i kind . ( rc_get [OpenFile] h ) kind
    ? & >= kind FK_STDIN <= kind FK_STDERR {
        ( push_ret vm @ Value { Nil } )
        ( push_ret vm ( str_lit `cannot close standard file` ) )
        ^ ( many )
    } {}
    ? == kind FK_PIPE_WRITE {
        : ~ OpenFile o ( rc_take [OpenFile] h )
        : i code ( __close_pipe o )
        ( rc_restore [OpenFile] h o )
        ^ ( __exit_values vm code )
    } {}
    ? == kind FK_PIPE_READ {
        : ~ OpenFile o ( rc_take [OpenFile] h )
        : i code ( __end_command o )
        ( rc_restore [OpenFile] h o )
        ^ ( __exit_values vm code )
    } {}
    ^ ( __done vm ( string_new ) ( __close_file h ) )
}

@ __valid_mode String m → b {
    : i c ( string_get m 0 )
    ? ! | == c 114 | == c 119 == c 97 { ^ F } {}
    : ~ i k 1
    ? == ( string_get m k ) 43 { = k + k 1 } {}
    ? == ( string_get m k ) 98 { = k + k 1 } {}
    ^ == k ( string_len m )
}

@ __open_named inout Vm vm String path String mode → !Value IoErr {
    : OpenFile o \ ( of_open ( string_data path ) ( string_get mode 0 ) ( string_contains mode `+` ) )
    ^ @ !Value IoErr { T ( new_file vm o ) }
}

@ __std_name inout Vm vm Coroutine co i b i n b input → !Ret Value {
    ? ! ( is_nil ( arg co b n 1 ) ) {
        : Value v ( mem_dup ( arg co b n 1 ) )
        : ~ Value f @ Value { Nil }
        ?? v {
            Str _x → {}
            Int _x → {}
            Num _x → {}
            _ → {
                : ( Rc OpenFile ) _h \ ( __arg_file vm co b n )
                = f ( mem_dup v )
            }
        }
        ? ( is_nil f ) {
            : ( Rc LStr ) x \ ( arg_str vm co b n 1 )
            : String path . ( rc_get [LStr] x ) text
            ?? ( __open_named vm path ( string_from ? input `r` `w` ) ) {
                T g → { = f g }
                F _e → {
                    : String m ( string_from `cannot open file '` )
                    ( string_append m path )
                    ( string_push_str m `' (No such file or directory)` )
                    ^ ( fail_str [Ret] co m )
                }
            }
        } {}
        ? input { = . vm input f } { = . vm output f }
    } {}
    ^ ( one ( mem_dup ? input . vm input . vm output ) )
}

@ io_lib inout Vm vm Coroutine co Fn fn i b i n → !Ret Value {
    ?? fn {
        IoOpen → {
            : ( Rc LStr ) x \ ( arg_str vm co b n 1 )
            : ~ String mode ( string_from `r` )
            ? ! ( is_nil ( arg co b n 2 ) ) {
                : ( Rc LStr ) y \ ( arg_str vm co b n 2 )
                = mode ( string_clone . ( rc_get [LStr] y ) text )
            } {}
            ? ! ( __valid_mode mode ) { ^ ( arg_error [Ret] vm co 2 `invalid mode` ) } {}
            : String path . ( rc_get [LStr] x ) text
            ?? ( __open_named vm path mode ) {
                T f → { ^ ( one f ) }
                F e → { ^ ( __io_fail vm path e ) }
            }
        }
        IoClose → {
            : ( Rc OpenFile ) h ? == n 0 \ ( __std_file vm co F ) \ ( __arg_file vm co b n )
            ^ ( __close_value vm co h )
        }
        FileClose → {
            : ( Rc OpenFile ) h \ ( __arg_file vm co b n )
            ^ ( __close_value vm co h )
        }
        FileCloseVar → {
            ?? ( arg co b n 1 ) {
                FileV fh → {
                    : ( Rc OpenFile ) h ( __file_of vm fh )
                    ? == FK_DISK . ( rc_get [OpenFile] h ) kind { : !v IoErr _r ( __close_file h ) } {}
                }
                _ → { : ( Rc OpenFile ) _h \ ( __arg_file vm co b n ) }
            }
            ^ ( none )
        }
        IoRead → {
            : ( Rc OpenFile ) h \ ( __std_file vm co T )
            : ( Vec Value ) fmts \ ( __formats vm co b n 1 )
            ^ ( __read_ret vm h fmts )
        }
        FileRead → {
            : ( Rc OpenFile ) h \ ( __arg_file vm co b n )
            : ( Vec Value ) fmts \ ( __formats vm co b n 2 )
            ^ ( __read_ret vm h fmts )
        }
        IoWrite → {
            : ( Rc OpenFile ) h \ ( __std_file vm co F )
            : Value self ( mem_dup . vm output )
            ^ ( __write_all vm co b n 1 h self )
        }
        FileWrite → {
            : ( Rc OpenFile ) h \ ( __arg_file vm co b n )
            : Value self ( mem_dup ( arg co b n 1 ) )
            ^ ( __write_all vm co b n 2 h self )
        }
        IoLines → {
            ? ( is_nil ( arg co b n 1 ) ) {
                : ( Rc OpenFile ) _h \ ( __std_file vm co T )
                : ( Vec Value ) fmts \ ( __formats vm co b n 2 )
                ^ ( one ( __lines_iter . vm input fmts F ) )
            } {}
            : ( Rc LStr ) x \ ( arg_str vm co b n 1 )
            ? > n 251 { ^ ( arg_error [Ret] vm co 252 `too many arguments` ) } {}
            : ( Vec Value ) fmts \ ( __formats vm co b n 2 )
            : String path . ( rc_get [LStr] x ) text
            ?? ( __open_named vm path ( string_from `r` ) ) {
                T f → {
                    ( push_ret vm ( __lines_iter f fmts T ) )
                    ( push_ret vm @ Value { Nil } )
                    ( push_ret vm @ Value { Nil } )
                    ( push_ret vm f )
                    ^ ( many )
                }
                F _e → {
                    : String m ( string_from `cannot open file '` )
                    ( string_append m path )
                    ( string_push_str m `' (No such file or directory)` )
                    ^ ( fail_str [Ret] co m )
                }
            }
        }
        FileLines → {
            : ( Rc OpenFile ) _h \ ( __arg_file vm co b n )
            ? > n 251 { ^ ( arg_error [Ret] vm co 252 `too many arguments` ) } {}
            : ( Vec Value ) fmts \ ( __formats vm co b n 2 )
            ^ ( one ( __lines_iter ( arg co b n 1 ) fmts F ) )
        }
        IoLinesIter → { ^ ( __lines_next vm co b ) }
        IoInput → { ^ ( __std_name vm co b n T ) }
        IoOutput → { ^ ( __std_name vm co b n F ) }
        IoTmpfile → {
            ?? ( fs_tempfile `` `lua_` ) {
                F e → { ^ ( __io_fail vm ( string_new ) e ) }
                T p → {
                    ?? ( __open_named vm p ( string_from `w+` ) ) {
                        F e → { ^ ( __io_fail vm p e ) }
                        T f → {
                            : !v IoErr _r ( file_delete ( string_data p ) )
                            ^ ( one f )
                        }
                    }
                }
            }
        }
        IoType → {
            \ ( need_any vm co b n 1 )
            ?? ( arg co b n 1 ) {
                FileV fh → {
                    : ( Rc OpenFile ) h ( __file_of vm fh )
                    ^ ( str_ret ( string_from ? == FK_CLOSED . ( rc_get [OpenFile] h ) kind `closed file` `file` ) )
                }
                _ → { ^ ( one @ Value { Nil } ) }
            }
        }
        IoPopen → {
            : ( Rc LStr ) x \ ( arg_str vm co b n 1 )
            : ~ String mode ( string_from `r` )
            ? ! ( is_nil ( arg co b n 2 ) ) {
                : ( Rc LStr ) y \ ( arg_str vm co b n 2 )
                = mode ( string_clone . ( rc_get [LStr] y ) text )
            } {}
            : String cmd . ( rc_get [LStr] x ) text
            ? != 0 ( nurl_str_eq ( string_data mode ) `w` ) { ^ ( one ( new_file vm ( of_command_input ( string_clone cmd ) ) ) ) } {}
            ? == 0 ( nurl_str_eq ( string_data mode ) `r` ) { ^ ( arg_error [Ret] vm co 2 `invalid mode` ) } {}
            ( flush_files vm )
            ( flush )
            : ( Vec s ) args ( vec_new [s] )
            ( vec_push [s] args `-c` )
            ( vec_push [s] args ( string_data cmd ) )
            ?? ( process_spawn `/bin/sh` args ) {
                F _e → { ^ ( nil_and vm ( string_from `cannot run the command` ) ) }
                T p → {
                    ( proc_close_stdin p )
                    ^ ( one ( new_file vm ( of_command_output p ) ) )
                }
            }
        }
        FileSeek → {
            : ( Rc OpenFile ) h \ ( __arg_file vm co b n )
            : ~ i whence 1
            ? ! ( is_nil ( arg co b n 2 ) ) {
                : ( Rc LStr ) x \ ( arg_str vm co b n 2 )
                : s w ( string_data . ( rc_get [LStr] x ) text )
                ? != 0 ( nurl_str_eq w `set` ) { = whence 0 } {
                    ? != 0 ( nurl_str_eq w `cur` ) { = whence 1 } {
                        ? != 0 ( nurl_str_eq w `end` ) { = whence 2 } {
                            : String m ( string_from `invalid option '` )
                            ( string_push_str m w )
                            ( string_push_char m 39 )
                            ^ ( arg_error [Ret] vm co 2 ( string_data m ) )
                        } } }
            } {}
            : i off \ ( opt_int vm co b n 3 0 )
            : ~ OpenFile o ( rc_take [OpenFile] h )
            : !i IoErr r ( of_seek o whence off )
            ( rc_restore [OpenFile] h o )
            ?? r {
                T at → { ^ ( int_ret at ) }
                F e → { ^ ( __io_fail vm ( string_new ) e ) }
            }
        }
        IoFlush → {
            : ( Rc OpenFile ) h \ ( __std_file vm co F )
            : ~ OpenFile o ( rc_take [OpenFile] h )
            : !v IoErr r ( of_flush o )
            ( rc_restore [OpenFile] h o )
            ?? r {
                T _x → { ^ ( one ( mem_dup . vm output ) ) }
                F e → { ^ ( __io_fail vm ( string_new ) e ) }
            }
        }
        FileFlush → {
            : ( Rc OpenFile ) h \ ( __arg_file vm co b n )
            : ~ OpenFile o ( rc_take [OpenFile] h )
            : !v IoErr r ( of_flush o )
            ( rc_restore [OpenFile] h o )
            ?? r {
                T _x → { ^ ( one ( mem_dup ( arg co b n 1 ) ) ) }
                F e → { ^ ( __io_fail vm ( string_new ) e ) }
            }
        }
        FileSetvbuf → {
            : ( Rc OpenFile ) h \ ( __arg_file vm co b n )
            : ( Rc LStr ) x \ ( arg_str vm co b n 2 )
            : s w ( string_data . ( rc_get [LStr] x ) text )
            : i m ? != 0 ( nurl_str_eq w `no` ) 0 ? != 0 ( nurl_str_eq w `line` ) 1 ? != 0 ( nurl_str_eq w `full` ) 2 -1
            ? < m 0 { ^ ( arg_error [Ret] vm co 2 `invalid option` ) } {}
            : ~ OpenFile o ( rc_take [OpenFile] h )
            = . o mode m
            ( rc_restore [OpenFile] h o )
            ^ ( yes_no T )
        }
        FileToString → {
            ?? ( arg co b n 1 ) {
                FileV fh → {
                    : ( Rc OpenFile ) h ( __file_of vm fh )
                    ? == FK_CLOSED . ( rc_get [OpenFile] h ) kind { ^ ( str_ret ( string_from `file (closed)` ) ) } {}
                    : String o ( string_from `file (0x` )
                    ( push_hex o # i fh 14 F )
                    ( string_push_char o 41 )
                    ^ ( str_ret o )
                }
                _ → { ^ ( arg_type_error [Ret] vm co b n 1 `FILE*` ) }
            }
        }
        _ → { ^ ( fail [Ret] co `not implemented` ) }
    }
}
