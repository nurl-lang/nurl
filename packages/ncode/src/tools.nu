// tools.nu — ncode's built-in tools: what the model can do on its own
// machine. Each is offered to the model as an OpenAI function tool
// (`builtin_tool_defs`) and run by `builtin_run`.
//
//   read_file   a text file with line numbers (a window of it: offset, limit)
//   write_file  create or overwrite a file (parents created)
//   edit_file   replace an exact piece of a file's text
//   list_dir    a directory's entries, directories marked with a `/`
//   find_files  paths that match a glob (`src/**/*.nu`)
//   search      lines that match a regular expression, under a directory
//   run_command a command line in the system shell — /bin/sh on Linux and
//               macOS, cmd.exe on Windows — with a timeout
//
// Paths are taken as the model writes them: relative to the working
// directory ncode runs in, or absolute; `/` and `\` both separate.
// Writing, editing and running ask the user first unless the session
// runs with --yes.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/io.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/std/process.nu`
$ `stdlib/std/sort.nu`
$ `stdlib/std/term.nu`
$ `stdlib/ext/json.nu`
$ `stdlib/ext/regex.nu`
$ `deps/openai/src/openai.nu`
$ `remote.nu`

// What a tool hands back to the model.
: ToolOut {
    String text
    b is_error
}

@ tool_ok s text → ToolOut { ^ @ ToolOut { ( string_from text ) F } }

@ tool_fail s text → ToolOut { ^ @ ToolOut { ( string_from text ) T } }

@ tool_fail2 s a s b → ToolOut {
    : String t ( string_from a )
    ( string_push_str t b )
    ^ @ ToolOut { t T }
}

// How a session lets tools act.
: ToolCtx {
    b auto_yes  // never ask
    b interactive  // stdin is a terminal the user answers on
    i cmd_timeout_ms  // run_command's default timeout
}

// The most a tool result may hold: what is left out is said so.
@ MAX_OUT → i { ^ 40000 }

// `t`, cut to MAX_OUT bytes — its head and its tail, the middle named.
@ clip sink String t → String {
    : i n ( string_len t )
    : i lim ( MAX_OUT )
    ? <= n lim { ^ t } {}
    : i half / lim 2
    : String out ( string_substr t 0 half )
    ( string_push_str out `\n… [` )
    ( string_push_int out - n * half 2 )
    ( string_push_str out ` bytes left out] …\n` )
    ( string_push_str out ( string_data ( string_substr t - n half half ) ) )
    ^ out
}

// ── JSON Schema helpers ─────────────────────────────────────────────

@ __prop Json props s name s ty s desc → v {
    : Json p ( json_obj_new )
    ( json_obj_set p `type` ( json_str_lit ty ) )
    ( json_obj_set p `description` ( json_str_lit desc ) )
    ( json_obj_set props name p )
}

@ __schema Json props ( Vec s ) required → Json {
    : Json sc ( json_obj_new )
    ( json_obj_set sc `type` ( json_str_lit `object` ) )
    ( json_obj_set sc `properties` props )
    : Json req ( json_arr_new )
    : ~ i k 0
    ~ < k ( vec_len [s] required ) {
        ( json_arr_push req ( json_str_lit ( vec_at [s] required k ) ) )
        = k + k 1
    }
    ( json_obj_set sc `required` req )
    ^ sc
}

@ __req1 s a → ( Vec s ) {
    : ( Vec s ) v ( vec_new [s] )
    ( vec_push [s] v a )
    ^ v
}

@ __req2 s a s b → ( Vec s ) {
    : ( Vec s ) v ( __req1 a )
    ( vec_push [s] v b )
    ^ v
}

@ __req3 s a s b s c → ( Vec s ) {
    : ( Vec s ) v ( __req2 a b )
    ( vec_push [s] v c )
    ^ v
}

@ builtin_tool_defs → ( Vec Json ) {
    : ( Vec Json ) out ( vec_new [Json] )

    : Json p1 ( json_obj_new )
    ( __prop p1 `path` `string` `File to read.` )
    ( __prop p1 `offset` `integer` `First line to show, counted from 1 (default 1).` )
    ( __prop p1 `limit` `integer` `How many lines to show (default 2000).` )
    ( vec_push [Json] out ( openai_tool `read_file` `Read a text file. Lines come numbered; read a large file in windows with offset and limit. A PNG or JPEG image is shown to you as an image.` ( __schema p1 ( __req1 `path` ) ) ) )

    : Json p2 ( json_obj_new )
    ( __prop p2 `path` `string` `File to write; missing parent directories are created.` )
    ( __prop p2 `content` `string` `The whole new content of the file.` )
    ( vec_push [Json] out ( openai_tool `write_file` `Create a file, or replace a file's whole content.` ( __schema p2 ( __req2 `path` `content` ) ) ) )

    : Json p3 ( json_obj_new )
    ( __prop p3 `path` `string` `File to edit.` )
    ( __prop p3 `old_string` `string` `The exact text to replace, as it is in the file (whitespace included). It must occur exactly once unless replace_all is true.` )
    ( __prop p3 `new_string` `string` `The text to put in its place.` )
    ( __prop p3 `replace_all` `boolean` `Replace every occurrence (default false).` )
    ( vec_push [Json] out ( openai_tool `edit_file` `Replace an exact piece of text in a file. Read the file first to copy the text exactly.` ( __schema p3 ( __req3 `path` `old_string` `new_string` ) ) ) )

    : Json p4 ( json_obj_new )
    ( __prop p4 `path` `string` `Directory to list (default: the working directory).` )
    ( vec_push [Json] out ( openai_tool `list_dir` `List a directory. Subdirectories end with /.` ( __schema p4 ( vec_new [s] ) ) ) )

    : Json p5 ( json_obj_new )
    ( __prop p5 `pattern` `string` `Glob pattern: * and ? within a name, ** for any depth, e.g. src/**/*.py` )
    ( vec_push [Json] out ( openai_tool `find_files` `Find files whose path matches a glob pattern.` ( __schema p5 ( __req1 `pattern` ) ) ) )

    : Json p6 ( json_obj_new )
    ( __prop p6 `pattern` `string` `Regular expression to look for in each line (. * + ? | () [] ^ $ \d \w \s).` )
    ( __prop p6 `path` `string` `File or directory to search (default: the working directory).` )
    ( __prop p6 `glob` `string` `Only search files whose name matches this glob, e.g. *.py` )
    ( vec_push [Json] out ( openai_tool `search` `Search file contents for a regular expression; answers path:line: text.` ( __schema p6 ( __req1 `pattern` ) ) ) )

    : Json p7 ( json_obj_new )
    ( __prop p7 `command` `string` ( shell_desc ) )
    ( __prop p7 `cwd` `string` `Directory to run in (default: the working directory).` )
    ( __prop p7 `timeout_ms` `integer` `Kill the command after this many milliseconds (default 120000).` )
    ( vec_push [Json] out ( openai_tool `run_command` `Run a command or script and return its exit code and output. Use it to build, test, run scripts and use git.` ( __schema p7 ( __req1 `command` ) ) ) )
    ^ out
}

@ on_windows → b { ^ == ( posix_const `O_NONBLOCK` ) -1 }

@ shell_desc → s {
    ? ( on_windows ) { ^ `Command line for cmd.exe (Windows). Use cmd syntax; run PowerShell with: powershell -NoProfile -Command "..."` } {}
    ^ `Command line for /bin/sh (POSIX shell syntax).`
}

// ── Arguments ───────────────────────────────────────────────────────

// T when the arguments give `k` as a string — "" included: a missing
// key and an empty string are different requests.
@ arg_has_str Json a s k → b {
    ?? ( json_obj_get a k ) { T v → { ^ ( json_is_str v ) } F → {} }
    ^ F
}

@ arg_str Json a s k → s {
    ?? ( json_obj_get a k ) { T v → { ^ ( json_str_data v ) } F → {} }
    ^ ``
}

@ arg_int Json a s k i dflt → i {
    ?? ( json_obj_get a k ) {
        T v → {
            ? ( json_is_num v ) { ^ ( json_as_int v ) } {}
            ? ( json_is_str v ) {
                : String sv ( string_from ( json_str_data v ) )
                ?? ( string_to_int sv ) { T n → { ^ n } F _ → {} }
            } {}
        }
        F → {}
    }
    ^ dflt
}

@ arg_bool Json a s k → b {
    ?? ( json_obj_get a k ) {
        T v → {
            ? ( json_is_bool v ) { ^ ( json_bool_val v ) } {}
            ? ( json_is_str v ) { ^ != 0 ( nurl_str_eq ( json_str_data v ) `true` ) } {}
        }
        F → {}
    }
    ^ F
}

// ── Asking the user ─────────────────────────────────────────────────

// May the tool go ahead? `what` says what it is about to do.
@ approve ToolCtx ctx s what → b {
    ? . ctx auto_yes { ^ T } {}
    // a /remote session asks the browser too (and once /remote has been
    // on, the keyboard is read through its channel)
    ? ( remote_keys ) { ^ ( remote_approve what ) } {}
    ? ! . ctx interactive { ^ F } {}
    ( nurl_eprint `\n` )
    ( nurl_eprint what )
    ( nurl_eprint `\n  allow? [y/N] ` )
    ( eflush )
    : String ans ( string_trim ( read_line ) )
    ^ | != 0 ( nurl_str_eq ( string_data ans ) `y` ) != 0 ( nurl_str_eq ( string_data ans ) `yes` )
}

@ __denied → ToolOut { ^ ( tool_fail `the user did not allow this (or ncode runs without a terminal to ask on and without --yes)` ) }

// ── read_file ───────────────────────────────────────────────────────

@ tool_read_file Json a → ToolOut {
    : s path ( arg_str a `path` )
    ? == ( nurl_str_len path ) 0 { ^ ( tool_fail `read_file needs a path` ) } {}
    : i first ( arg_int a `offset` 1 )
    : i limit ( arg_int a `limit` 2000 )
    ?? ( read_file path ) {
        T text → {
            : ( Vec String ) lines ( string_split text `\n` )
            // a last newline ends the last line; it starts no new one
            : i n0 ( vec_len [String] lines )
            : i n ? & > n0 0 ( string_ends_with text `\n` ) - n0 1 n0
            : i from ? < first 1 0 - first 1
            : i to ? > + from limit n n + from limit
            : String out ( string_with_cap 256 )
            : ~ i k from
            ~ < k to {
                : String ln ( vec_at [String] lines k )
                : String num ( string_new )
                ( string_push_int num + k 1 )
                : ~ i pad - 6 ( string_len num )
                ~ > pad 0 { ( string_push_str out ` ` ) = pad - pad 1 }
                ( string_push_str out ( string_data num ) )
                ( string_push_str out `\t` )
                // a CRLF file's lines come without their CR
                : i ll ( string_len ln )
                ? & > ll 0 == ( string_get ln - ll 1 ) 13 {
                    ( string_push_str out ( string_data ( string_substr ln 0 - ll 1 ) ) )
                } { ( string_push_str out ( string_data ln ) ) }
                ( string_push_str out `\n` )
                = k + k 1
            }
            ? == n 0 { ( string_push_str out `(empty file)\n` ) } {}
            ? < to n {
                ( string_push_str out `… (` )
                ( string_push_int out - n to )
                ( string_push_str out ` more lines; read on with offset ` )
                ( string_push_int out + to 1 )
                ( string_push_str out `)\n` )
            } {}
            ^ @ ToolOut { ( clip out ) F }
        }
        F e → { ^ ( tool_fail2 `cannot read the file: ` ( io_err_msg e ) ) }
    }
}

// ── write_file / edit_file ──────────────────────────────────────────

@ __ensure_parent s path → v {
    : String dir ( path_dirname path )
    ? & > ( string_len dir ) 0 == 0 ( nurl_str_eq ( string_data dir ) `.` ) {
        ?? ( dir_create_all ( string_data dir ) ) { T _ → {} F _ → {} }
    } {}
}

@ tool_write_file ToolCtx ctx Json a → ToolOut {
    : s path ( arg_str a `path` )
    : s content ( arg_str a `content` )
    ? == ( nurl_str_len path ) 0 { ^ ( tool_fail `write_file needs a path` ) } {}
    ? ( arg_has_str a `content` ) {} { ^ ( tool_fail `write_file needs the content (an empty string for an empty file)` ) }
    : String what ( string_from `write_file ` )
    ( string_push_str what path )
    ( string_push_str what ` (` )
    ( string_push_int what ( nurl_str_len content ) )
    ( string_push_str what ` bytes)` )
    ? ( approve ctx ( string_data what ) ) {} { ^ ( __denied ) }
    ( __ensure_parent path )
    ?? ( write_file path content ) {
        T _ → {
            : String m ( string_from `wrote ` )
            ( string_push_str m path )
            ^ @ ToolOut { m F }
        }
        F e → { ^ ( tool_fail2 `cannot write the file: ` ( io_err_msg e ) ) }
    }
}

@ tool_edit_file ToolCtx ctx Json a → ToolOut {
    : s path ( arg_str a `path` )
    : b all ( arg_bool a `replace_all` )
    ? == ( nurl_str_len path ) 0 { ^ ( tool_fail `edit_file needs a path` ) } {}
    ? == ( nurl_str_len ( arg_str a `old_string` ) ) 0 { ^ ( tool_fail `edit_file needs the old_string to replace (to write a whole file, use write_file)` ) } {}
    ? ( arg_has_str a `new_string` ) {} { ^ ( tool_fail `edit_file needs the new_string (an empty string to delete the old_string)` ) }
    : String text ?? ( read_file path ) {
        T t → t
        F e → { ^ ( tool_fail2 `cannot read the file: ` ( io_err_msg e ) ) }
    }
    // the text as given; failing that, in a file whose every line ends in
    // CRLF, with its LFs as CRLF — read_file shows such a file's lines
    // without their CR, and text copied from it gets them back
    : ~ String old ( string_from ( arg_str a `old_string` ) )
    : ~ String new ( string_from ( arg_str a `new_string` ) )
    : ~ i count ( string_count text ( string_data old ) )
    ? & == count 0 & ( __crlf_only text ) ! ( string_contains old `\r` ) {
        = old ( string_replace old `\n` `\r\n` )
        // only bare LFs: a CRLF the replacement has already stays one
        = new ( string_replace ( string_replace new `\r\n` `\n` ) `\n` `\r\n` )
        = count ( string_count text ( string_data old ) )
    } {}
    ? == count 0 { ^ ( tool_fail `old_string is not in the file: read the file again and copy the text exactly, whitespace included` ) } {}
    ? & > count 1 ! all {
        : String m ( string_from `old_string occurs ` )
        ( string_push_int m count )
        ( string_push_str m ` times: give more of the surrounding text so it occurs once, or set replace_all` )
        ^ @ ToolOut { m T }
    } {}
    : String what ( string_from `edit_file ` )
    ( string_push_str what path )
    ( string_push_str what `\n- ` )
    ( string_push_str what ( arg_str a `old_string` ) )
    ( string_push_str what `\n+ ` )
    ( string_push_str what ( arg_str a `new_string` ) )
    ? ( approve ctx ( string_data what ) ) {} { ^ ( __denied ) }
    // the file as it is now: an editor may have changed it while the
    // approval waited, and the edit must not undo that
    ?? ( read_file path ) {
        T now → {
            ? ( string_eq now text ) {} { ^ ( tool_fail `the file changed while the edit waited for approval: read it again` ) }
        }
        F e → { ^ ( tool_fail2 `cannot read the file: ` ( io_err_msg e ) ) }
    }
    : String result ( string_replace text ( string_data old ) ( string_data new ) )
    ?? ( write_file path ( string_data result ) ) {
        T _ → {
            : String m ( string_from `edited ` )
            ( string_push_str m path )
            ( string_push_str m ` (` )
            ( string_push_int m count )
            ( string_push_str m ? == count 1 ` replacement)` ` replacements)` )
            ^ @ ToolOut { m F }
        }
        F e → { ^ ( tool_fail2 `cannot write the file: ` ( io_err_msg e ) ) }
    }
}

// T when `file` has line ends and every one is CRLF.
@ __crlf_only String file → b {
    : i crlf ( string_count file `\r\n` )
    ^ & > crlf 0 == crlf ( string_count file `\n` )
}

// ── list_dir / find_files ───────────────────────────────────────────

@ __is_dir s path → b {
    ?? ( fs_stat path ) { T st → { ^ ( stat_is_dir st ) } F _ → {} }
    ^ F
}

@ tool_list_dir Json a → ToolOut {
    : s p0 ( arg_str a `path` )
    : s dir ? == ( nurl_str_len p0 ) 0 `.` p0
    ?? ( dir_list dir ) {
        T names → {
            ( sort_by [String] names \ String x String y → i { ^ ( nurl_str_cmp ( string_data x ) ( string_data y ) ) } )
            : String out ( string_with_cap 256 )
            : ~ i k 0
            ~ < k ( vec_len [String] names ) {
                : String nm ( vec_at [String] names k )
                ? | != 0 ( nurl_str_eq ( string_data nm ) `.` ) != 0 ( nurl_str_eq ( string_data nm ) `..` ) {} {
                    ( string_push_str out ( string_data nm ) )
                    : String full ( path_join dir ( string_data nm ) )
                    ? ( __is_dir ( string_data full ) ) { ( string_push_str out `/` ) } {}
                    ( string_push_str out `\n` )
                }
                = k + k 1
            }
            ? == ( string_len out ) 0 { ( string_push_str out `(empty directory)\n` ) } {}
            ^ @ ToolOut { ( clip out ) F }
        }
        F e → { ^ ( tool_fail2 `cannot list the directory: ` ( io_err_msg e ) ) }
    }
}

@ tool_find_files Json a → ToolOut {
    : s pat ( arg_str a `pattern` )
    ? == ( nurl_str_len pat ) 0 { ^ ( tool_fail `find_files needs a pattern` ) } {}
    // the glob takes `/` only
    : String norm ( string_replace ( string_from pat ) `\\` `/` )
    ?? ( fs_glob ( string_data norm ) ) {
        T paths → {
            ( sort_by [String] paths \ String x String y → i { ^ ( nurl_str_cmp ( string_data x ) ( string_data y ) ) } )
            : String out ( string_with_cap 256 )
            : i n ( vec_len [String] paths )
            : ~ i k 0
            ~ & < k n < k 1000 {
                ( string_push_str out ( string_data ( vec_at [String] paths k ) ) )
                ( string_push_str out `\n` )
                = k + k 1
            }
            ? > n 1000 {
                ( string_push_str out `… and ` )
                ( string_push_int out - n 1000 )
                ( string_push_str out ` more\n` )
            } {}
            ? == n 0 { ( string_push_str out `(no matches)\n` ) } {}
            ^ @ ToolOut { ( clip out ) F }
        }
        F e → { ^ ( tool_fail2 `cannot search: ` ( io_err_msg e ) ) }
    }
}

// ── search ──────────────────────────────────────────────────────────

// Directories a search does not enter: version control and the usual
// dependency and build trees.
@ __skip_dir s name → b {
    ? != 0 ( nurl_str_starts name `.` ) { ^ T } {}
    ^ | | != 0 ( nurl_str_eq name `node_modules` ) != 0 ( nurl_str_eq name `target` ) | != 0 ( nurl_str_eq name `__pycache__` ) != 0 ( nurl_str_eq name `deps` )
}

: SearchState {
    String out
    i hits
    i files
}

@ MAX_HITS → i { ^ 300 }

@ __search_file Regex re s path inout SearchState st → v {
    ? >= . st hits ( MAX_HITS ) { ^ } {}
    ?? ( read_file path ) {
        T text → {
            // a file with a NUL in its first 8 KiB is taken for binary
            : i n ( string_len text )
            : ~ i k 0
            : i probe ? < n 8192 n 8192
            ~ < k probe { ? == ( string_get text k ) 0 { ^ } {} = k + k 1 }
            = . st files + . st files 1
            : ( Vec String ) lines ( string_split text `\n` )
            : ~ i ln 0
            ~ & < ln ( vec_len [String] lines ) < . st hits ( MAX_HITS ) {
                : String line ( vec_at [String] lines ln )
                ? ( regex_test re ( string_data line ) ) {
                    ( string_push_str . st out path )
                    ( string_push_str . st out `:` )
                    ( string_push_int . st out + ln 1 )
                    ( string_push_str . st out `: ` )
                    ? > ( string_len line ) 400 {
                        ( string_push_str . st out ( string_data ( string_substr line 0 400 ) ) )
                        ( string_push_str . st out `…` )
                    } { ( string_push_str . st out ( string_data line ) ) }
                    ( string_push_str . st out `\n` )
                    = . st hits + . st hits 1
                } {}
                = ln + ln 1
            }
        }
        F _ → {}
    }
}

@ __search_tree Regex re s dir s glob inout SearchState st i depth → v {
    ? | > depth 40 >= . st hits ( MAX_HITS ) { ^ } {}
    ?? ( dir_list dir ) {
        T names → {
            ( sort_by [String] names \ String x String y → i { ^ ( nurl_str_cmp ( string_data x ) ( string_data y ) ) } )
            : ~ i k 0
            ~ < k ( vec_len [String] names ) {
                : String nm ( vec_at [String] names k )
                ? | != 0 ( nurl_str_eq ( string_data nm ) `.` ) != 0 ( nurl_str_eq ( string_data nm ) `..` ) {} {
                    : String full ? ( nurl_str_eq dir `.` ) ( string_clone nm ) ( path_join dir ( string_data nm ) )
                    ? ( __is_dir ( string_data full ) ) {
                        ? ( __skip_dir ( string_data nm ) ) {} { ( __search_tree re ( string_data full ) glob st + depth 1 ) }
                    } {
                        ? | == ( nurl_str_len glob ) 0 ( fs_match glob ( string_data nm ) ) {
                            ( __search_file re ( string_data full ) st )
                        } {}
                    }
                }
                = k + k 1
            }
        }
        F _ → {}
    }
}

@ tool_search Json a → ToolOut {
    : s pat ( arg_str a `pattern` )
    ? == ( nurl_str_len pat ) 0 { ^ ( tool_fail `search needs a pattern` ) } {}
    : s p0 ( arg_str a `path` )
    : String root ( string_from ? == ( nurl_str_len p0 ) 0 `.` p0 )
    : String glob ( string_from ( arg_str a `glob` ) )
    : Regex re ?? ( regex_compile pat ) {
        T r → r
        F _ → { ^ ( tool_fail `the pattern is not a regular expression this search understands (. * + ? | () [] ^ $ \d \w \s and escapes)` ) }
    }
    : ~ SearchState st @ SearchState { ( string_with_cap 256 ) 0 0 }
    ? ( __is_dir ( string_data root ) ) { ( __search_tree re ( string_data root ) ( string_data glob ) st 0 ) } {
        // a file named as the root that cannot be read is an error, not a
        // search that found nothing
        ?? ( read_file ( string_data root ) ) {
            T _ → { ( __search_file re ( string_data root ) st ) }
            F e → { ^ ( tool_fail2 `cannot search there: ` ( io_err_msg e ) ) }
        }
    }
    ? == . st hits 0 {
        : String m ( string_from `no matches (in ` )
        ( string_push_int m . st files )
        ( string_push_str m ` files)\n` )
        ^ @ ToolOut { m F }
    } {}
    ? >= . st hits ( MAX_HITS ) { ( string_push_str . st out `… (stopped at 300 matches: narrow the pattern or the path)\n` ) } {}
    ^ @ ToolOut { ( clip . st out ) F }
}

// ── run_command ─────────────────────────────────────────────────────

@ tool_run_command ToolCtx ctx Json a → ToolOut {
    : s cmd ( arg_str a `command` )
    ? == ( nurl_str_len cmd ) 0 { ^ ( tool_fail `run_command needs a command` ) } {}
    : s cwd ( arg_str a `cwd` )
    : i to ( arg_int a `timeout_ms` . ctx cmd_timeout_ms )
    : String what ( string_from `run_command: ` )
    ( string_push_str what cmd )
    ? > ( nurl_str_len cwd ) 0 {
        ( string_push_str what `   (in ` )
        ( string_push_str what cwd )
        ( string_push_str what `)` )
    } {}
    ? ( approve ctx ( string_data what ) ) {} { ^ ( __denied ) }
    ?? ( process_run_shell_ex cmd `` cwd ? > to 0 to . ctx cmd_timeout_ms ) {
        T o → {
            : String out ( string_with_cap 256 )
            ? ( output_timed_out o ) {
                ( string_push_str out `[killed: still running after ` )
                ( string_push_int out to )
                ( string_push_str out ` ms]\n` )
            } {
                ( string_push_str out `[exit ` )
                ( string_push_int out ( output_exit_code o ) )
                ( string_push_str out `]\n` )
            }
            ( string_push_str out ( output_stdout o ) )
            ? > ( output_stderr_len o ) 0 {
                ? & > ( output_stdout_len o ) 0 ! ( string_ends_with out `\n` ) { ( string_push_str out `\n` ) } {}
                ( string_push_str out `[stderr]\n` )
                ( string_push_str out ( output_stderr o ) )
            } {}
            // cmd.exe and Windows programs end lines with CRLF: the model reads LF
            ^ @ ToolOut { ( clip ( string_replace out `\r\n` `\n` ) ) ! ( output_success o ) }
        }
        F e → { ^ ( tool_fail2 `cannot run the command: ` ( process_err_name e ) ) }
    }
}

// ── Dispatch ────────────────────────────────────────────────────────

@ is_builtin s name → b {
    ^ | | | != 0 ( nurl_str_eq name `read_file` ) != 0 ( nurl_str_eq name `write_file` ) | != 0 ( nurl_str_eq name `edit_file` ) != 0 ( nurl_str_eq name `list_dir` ) | | != 0 ( nurl_str_eq name `find_files` ) != 0 ( nurl_str_eq name `search` ) != 0 ( nurl_str_eq name `run_command` )
}

@ builtin_run ToolCtx ctx s name Json a → ToolOut {
    ? ( nurl_str_eq name `read_file` ) { ^ ( tool_read_file a ) } {}
    ? ( nurl_str_eq name `write_file` ) { ^ ( tool_write_file ctx a ) } {}
    ? ( nurl_str_eq name `edit_file` ) { ^ ( tool_edit_file ctx a ) } {}
    ? ( nurl_str_eq name `list_dir` ) { ^ ( tool_list_dir a ) } {}
    ? ( nurl_str_eq name `find_files` ) { ^ ( tool_find_files a ) } {}
    ? ( nurl_str_eq name `search` ) { ^ ( tool_search a ) } {}
    ? ( nurl_str_eq name `run_command` ) { ^ ( tool_run_command ctx a ) } {}
    ^ ( tool_fail2 `no such tool: ` name )
}
