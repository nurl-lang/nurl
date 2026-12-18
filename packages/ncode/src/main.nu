// ncode — a light coding agent for the terminal, on any OpenAI-compatible
// chat API.
//
//   ncode                         talk with it (type /help)
//   ncode -p "fix the failing test"   one task, then exit
//   echo "…" | ncode              the task from stdin
//
// Where the model is: --base-url, --model, --api-key-env (or NCODE_BASE_URL,
// NCODE_MODEL, NCODE_API_KEY_ENV, or a config file). See README.md.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/io.nu`
$ `stdlib/std/args.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/std/term.nu`
$ `stdlib/std/signal.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/ext/json.nu`
$ `deps/openai/src/openai.nu`
$ `tools.nu`
$ `mcp.nu`
$ `config.nu`
$ `wizard.nu`
$ `trust.nu`
$ `remote.nu`
$ `saved.nu`
$ `images.nu`
$ `stdlib/std/time.nu`
$ `stdlib/ext/http.nu`
$ `stdlib/core/option.nu`

@ VERSION → s { ^ `0.7.0` }

// ── Output ──────────────────────────────────────────────────────────

// Colors only on a terminal and without NO_COLOR; `tty` alone lets a
// placeholder line be taken back.
: Ui {
    b color
    b tty
}

@ ui_new → Ui {
    : b no_color ?? ( env_get `NO_COLOR` ) { T v → > ( string_len v ) 0 F → F }
    : b tty ( term_is_tty 1 )
    ^ @ Ui { & tty ! no_color tty }
}

// ESC cannot ride in a backtick literal: term.nu's builders put it in.
@ __sgr Ui ui i code → v {
    ? . ui color { ( nurl_print ( string_data ( ansi_sgr code ) ) ) } {}
}

@ ui_dim Ui ui → v { ( __sgr ui 2 ) }

@ ui_tool Ui ui → v { ( __sgr ui 36 ) }

@ ui_err Ui ui → v { ( __sgr ui 31 ) }

@ ui_reset Ui ui → v { ( __sgr ui 0 ) }

// Back to the start of the line, and wipe it.
@ ui_wipe_line Ui ui → v {
    : String s ( string_from `\r` )
    ( string_push_char s 27 )
    ( string_push_str s `[2K` )
    ( nurl_print ( string_data s ) )
}

@ __is_ws i c → b { ^ | | == c 32 == c 10 | == c 9 == c 13 }

// The first line of `t` that is not blank, at most `n` bytes of it; and
// how many lines are left after it.
@ __first_line s t i n → String {
    : String src ( string_trim ( string_from t ) )
    : ~ i k 0
    : i len ( string_len src )
    ~ & < k len & < k n != ( string_get src k ) 10 { = k + k 1 }
    : String out ( string_trim_end ( string_substr src 0 k ) )
    ? & < k len != ( string_get src k ) 10 { ( string_push_str out ` …` ) } {}
    ^ out
}

// Streamed text, printed tidily: blank space before the first words is
// dropped, and blank space after the last is held back until more words
// follow (a run of blank lines becomes one).
: Pen {
    String held
    b started
}

@ pen_new → Pen { ^ @ Pen { ( string_new ) F } }

@ __has_words s t → b {
    : String src ( string_from t )
    : ~ i k 0
    ~ < k ( string_len src ) {
        ? ( __is_ws ( string_get src k ) ) {} { ^ T }
        = k + k 1
    }
    ^ F
}

@ pen_put inout Pen p s piece → v {
    : String t ( string_from piece )
    : i n ( string_len t )
    : ~ i e n
    ~ & > e 0 ( __is_ws ( string_get t - e 1 ) ) { = e - e 1 }
    ? == e 0 {
        ? . p started { ( string_push_str . p held piece ) } {}
        ^
    } {}
    : ~ i b 0
    ? . p started {
        ? > ( string_count . p held `\n` ) 2 { ( nurl_print `\n\n` ) } { ( nurl_print ( string_data . p held ) ) }
    } {
        ~ ( __is_ws ( string_get t b ) ) { = b + b 1 }
        = . p started T
    }
    ( nurl_print ( string_data ( string_substr t b - e b ) ) )
    = . p held ( string_substr t e - n e )
}

// `p` as the transcript shows it: relative to the working directory
// when it is under it ("." for the directory itself).
@ __rel s p → String {
    : String cwd ?? ( env_cwd ) { T c → c F _ → ( string_new ) }
    : String path ( string_from p )
    ? == ( string_len cwd ) 0 { ^ path } {}
    ? != 0 ( nurl_str_eq p ( string_data cwd ) ) { ^ ( string_from `.` ) } {}
    : String pre ( string_clone cwd )
    ? ( string_ends_with pre `/` ) {} { ( string_push_str pre `/` ) }
    ? ( string_starts_with path ( string_data pre ) ) {
        ^ ( string_substr path ( string_len pre ) - ( string_len path ) ( string_len pre ) )
    } {}
    ^ path
}

// What a tool call is about, for the transcript: a built-in tool's main
// argument, or the arguments as written.
@ __call_args s name s raw → String {
    : String out ( string_new )
    ?? ( json_parse raw ) {
        T a → {
            ? ( json_is_obj a ) {
                ? != 0 ( nurl_str_eq name `run_command` ) {
                    ( string_push_str out ( arg_str a `command` ) )
                    : String dir ( __rel ( arg_str a `cwd` ) )
                    ? & > ( string_len dir ) 0 == 0 ( nurl_str_eq ( string_data dir ) `.` ) {
                        ( string_push_str out `  (in ` )
                        ( string_push_str out ( string_data dir ) )
                        ( string_push_str out `)` )
                    } {}
                    ^ out
                } {}
                ? | != 0 ( nurl_str_eq name `find_files` ) != 0 ( nurl_str_eq name `search` ) {
                    ( string_push_str out ( arg_str a `pattern` ) )
                    ? > ( nurl_str_len ( arg_str a `path` ) ) 0 {
                        ( string_push_str out ` in ` )
                        ( string_push_str out ( string_data ( __rel ( arg_str a `path` ) ) ) )
                    } {}
                    ? > ( nurl_str_len ( arg_str a `glob` ) ) 0 {
                        ( string_push_str out ` (` )
                        ( string_push_str out ( arg_str a `glob` ) )
                        ( string_push_str out `)` )
                    } {}
                    ^ out
                } {}
                ? ( is_builtin name ) {
                    ( string_push_str out ( string_data ( __rel ( arg_str a `path` ) ) ) )
                    ^ out
                } {}
            } {}
        }
        F _ → {}
    }
    ( string_push_str out raw )
    ^ out
}

// How a call looks in the transcript: `name(what)`, cut short.
@ __call_line s name s args → String {
    : String out ( string_from name )
    ( string_push_str out `(` )
    ( string_push_str out ( string_data ( __first_line ( string_data ( __call_args name args ) ) 160 ) ) )
    ( string_push_str out `)` )
    ^ out
}

// How a result looks in the transcript: its first line (after
// run_command's "[exit 0]"), and how many more there are.
@ __result_line s text → String {
    : String t ( string_trim ( string_from text ) )
    : ~ String body ( string_clone t )
    : ~ String out ( string_new )
    ?? ( string_index_of t `\n` ) {
        T nl → {
            : String head ( string_substr t 0 nl )
            ? & ( string_starts_with head `[exit ` ) ( string_ends_with head `]` ) {
                ? != 0 ( nurl_str_eq ( string_data head ) `[exit 0]` ) {} {
                    ( string_push_str out ( string_data head ) )
                    ( string_push_str out ` ` )
                }
                = body ( string_trim ( string_substr t + nl 1 - - ( string_len t ) nl 1 ) )
            } {}
        }
        F → {}
    }
    ? == ( string_len body ) 0 {
        ? == ( string_len out ) 0 { ( string_push_str out `(no output)` ) } {}
        ^ out
    } {}
    ( string_push_str out ( string_data ( __first_line ( string_data body ) 120 ) ) )
    : i more ( string_count body `\n` )
    ? > more 0 {
        ( string_push_str out `  (+` )
        ( string_push_int out more )
        ( string_push_str out ? == more 1 ` line)` ` lines)` )
    } {}
    ^ out
}

// ── The session ─────────────────────────────────────────────────────

: Session {
    Config cfg
    OpenAI api
    ToolCtx ctx
    McpHub hub
    ( Vec Json ) tools
    ( Vec Json ) msgs
    Ui ui
    i prompt_tokens  // every request's, summed
    i completion_tokens
    i ctx_tokens  // the conversation as the model last read it (prompt and reply)
    i n_ctx  // the model's context (0: not known)
    i win_tries  // times the server was asked for it
    i compressed  // times the conversation was compressed
    b overflow  // the last request failed: the conversation is longer than the context
    b ctx_est  // ctx_tokens is an estimate (no usage came, or compressed since)
    i ctx_msgs  // the messages ctx_tokens counts (those after it are estimated)
    String sid  // the saved conversation's id ("": not saved)
    String summary  // the last compression's: the system prompt carries it
    String title  // the first request's first line
    i created  // ms
    b save_warned  // a save failed (said once)
    // the saved /remote session (JSON), kept while /remote is not on: a
    // conversation taken up that could not rejoin it, or a one-shot turn
    String remote_keep
    // images (images.nu): those attached for the next message (/image,
    // --image, a /remote browser's), those read_file returned this round
    // (sent after its results), whether the server takes them (0 not known
    // yet, 1 it took one, -1 it refused them), and the last request's error
    ( Vec Img ) pend
    ( Vec Img ) round
    i vision
    String req_err
    // the flags that ran it, as `ncode … --resume ID` takes them again
    // (__again_flags; F: they cannot be written for the shell safely)
    ? String again
    // the system prompt's template this conversation started with
    // (__prompt_template): a compression keeps it, /clear reads it anew
    String tmpl
    b save_bad  // the latest save failed (save_warned: it was said)
}

@ __again0 → ( Locked String ) { ^ ( locked_new [String] ( string_new ) ) }

// The way back as of the last save: what the signal watcher (__sig_watch)
// says when ncode is stopped in the middle of a turn.
: ( Locked String ) g_again ( __again0 )

@ __os_name → s {
    ? ( on_windows ) { ^ `Windows` } {}
    ^ `a POSIX system (Linux or macOS)`
}

// The system prompt as ncode ships it: {cwd}, {os} and {shell} stand for
// the working directory, the operating system and run_command's shell.
@ system_prompt_default → String {
    : String p ( string_with_cap 1024 )
    ( string_push_str p `You are ncode, a coding agent. You work in the user's project on their own computer, through tools: you read, search, write and edit files and run commands. ` )
    ( string_push_str p `Working directory: {cwd}\nOperating system: {os}\nShell for run_command: {shell}\n\n` )
    ( string_push_str p `How to work:\n` )
    ( string_push_str p `- Look before you act: list, search and read the files a task is about; never guess what a file holds.\n` )
    ( string_push_str p `- To change a file, use edit_file with text copied exactly from read_file; write_file for new files.\n` )
    ( string_push_str p `- Run the project's build and tests with run_command to check your work.\n` )
    ( string_push_str p `- Call tools until the task is done, then answer briefly: what you did and what you found.\n` )
    ( string_push_str p `- If a tool fails, read its error and fix the call instead of repeating it.\n` )
    ^ p
}

// The system prompt's text before its {cwd}, {os} and {shell} are filled
// in: the user's own (config_prompt_file) when it holds anything, else the
// built-in. Read as a conversation starts (session_reset), so an edit
// counts from the next one (/clear) on.
@ __prompt_template → String {
    : String f ( config_prompt_file )
    ? & > ( string_len f ) 0 ( file_exists ( string_data f ) ) {
        ?? ( read_file ( string_data f ) ) {
            T t → { ? > ( string_len ( string_trim t ) ) 0 { ^ t } {} }
            F _ → {}
        }
    } {}
    ^ ( system_prompt_default )
}

// The user's system prompt file, made from the built-in when there is
// none yet — the text to tune ncode by hand (and to delete for the
// built-in of a newer ncode). Its path when made now, else "".
@ prompt_file_ensure → String {
    : String f ( config_prompt_file )
    ? | == ( string_len f ) 0 ( file_exists ( string_data f ) ) { ^ ( string_new ) } {}
    : !v IoErr _d ( dir_create_all ( string_data ( path_dirname ( string_data f ) ) ) )
    // written whole beside it first, then linked in: a link never replaces
    // a file — one another ncode made meanwhile, or the user's edit, stays
    // — and a write that fails part way leaves nothing behind
    // (the temporary file made exclusively: no other start writes it)
    : String tmp ?? ( fs_tempfile ( string_data ( path_dirname ( string_data f ) ) ) `.system_prompt.` ) {
        T t → t
        F _ → { ^ ( string_new ) }
    }
    : String t ( system_prompt_default )
    : ~ b made F
    ?? ( write_file ( string_data tmp ) ( string_data t ) ) {
        T _ → { ?? ( fs_link ( string_data tmp ) ( string_data f ) ) { T _ → { = made T } F _ → {} } }
        F _ → {}
    }
    : !v IoErr _x ( file_delete ( string_data tmp ) )
    ^ ? made f ( string_new )
}

@ system_prompt s tmpl s cwd → String {
    // ({cwd} last: a directory's name may hold the other two)
    : String t ( string_from tmpl )
    : String t1 ( string_replace t `{os}` ( __os_name ) )
    : String t2 ( string_replace t1 `{shell}` ? ( on_windows ) `cmd.exe` `/bin/sh` )
    : String p ( string_replace t2 `{cwd}` cwd )
    // the project's own instructions for agents
    : ~ i k 0
    : ( Vec s ) names ( vec_new [s] )
    ( vec_push [s] names `AGENTS.md` )
    ( vec_push [s] names `NCODE.md` )
    ~ < k ( vec_len [s] names ) {
        : s nm ( vec_at [s] names k )
        ? ( file_exists nm ) {
            ?? ( read_file nm ) {
                T t → {
                    ( string_push_str p `\nThe project's instructions (` )
                    ( string_push_str p nm )
                    ( string_push_str p `):\n` )
                    ? > ( string_len t ) 20000 {
                        ( string_push_str p ( string_data ( string_substr t 0 20000 ) ) )
                        ( string_push_str p `\n…(cut)\n` )
                    } { ( string_push_str p ( string_data t ) ) }
                }
                F _ → {}
            }
        } {}
        = k + k 1
    }
    ^ p
}

// The system prompt for this directory, with the last compression's
// summary in it when there is one.
@ __system_now Session ss → String {
    : String cwd ?? ( env_cwd ) { T c → c F _ → ( string_from `.` ) }
    : String tm ? > ( string_len . ss tmpl ) 0 ( string_clone . ss tmpl ) ( __prompt_template )
    : String sp ( system_prompt ( string_data tm ) ( string_data cwd ) )
    ? > ( string_len . ss summary ) 0 {
        ( string_push_str sp `\n\n## The conversation so far (compressed)\n\nThe earlier turns of this session were replaced by this summary, which you wrote:\n\n` )
        ( string_push_str sp ( string_data . ss summary ) )
    } {}
    ^ sp
}

// A new conversation: its own id, when conversations are saved.
@ session_reset inout Session ss → v {
    = . ss summary ( string_new )
    = . ss title ( string_new )
    = . ss created 0
    = . ss remote_keep ( string_new )
    = . ss sid ? . . ss cfg save_sessions ( saved_new_id ) ( string_new )
    = . ss msgs ( vec_new [Json] )
    // (no image read in the conversation before goes into this one)
    = . ss round ( vec_new [Img] )
    ( locked_set [String] g_again ( string_new ) )
    = . ss tmpl ( __prompt_template )
    ( vec_push [Json] . ss msgs ( openai_msg `system` ( string_data ( __system_now ss ) ) ) )
}

// The first request's first line, cut short: the conversation's title.
@ __title_of ( Vec Json ) msgs → String {
    : ~ i k 0
    ~ < k ( vec_len [Json] msgs ) {
        : Json m ( vec_at [Json] msgs k )
        ? != 0 ( nurl_str_eq ( string_data ( saved_str m `role` ) ) `user` ) {
            ^ ( saved_title ( string_data ( img_msg_text m ) ) )
        } {}
        = k + k 1
    }
    ^ ( string_new )
}

// The conversation to disk (saved.nu), once there is something in it:
// after every turn, so a crash loses at most the turn going on.
@ session_save inout Session ss → v {
    ? | ! . . ss cfg save_sessions == ( string_len . ss sid ) 0 { ^ } {}
    ? & <= ( vec_len [Json] . ss msgs ) 1 == ( string_len . ss summary ) 0 { ^ } {}
    : i now ( now_ms )
    ? == . ss created 0 { = . ss created now } {}
    ? == ( string_len . ss title ) 0 { = . ss title ( __title_of . ss msgs ) } {}
    : Json conv ( json_obj_new )
    : b _1 ( json_obj_set conv `version` ( json_int 1 ) )
    : b _2 ( json_obj_set conv `summary` ( json_str_lit ( string_data . ss summary ) ) )
    : b _3 ( json_obj_set conv `compressed` ( json_int . ss compressed ) )
    : b _4 ( json_obj_set conv `prompt_tokens` ( json_int . ss prompt_tokens ) )
    : b _5 ( json_obj_set conv `completion_tokens` ( json_int . ss completion_tokens ) )
    : Json arr ( json_arr_new )
    : ~ i k 1
    ~ < k ( vec_len [Json] . ss msgs ) {
        : b _p ( json_arr_push arr ( json_clone ( vec_at [Json] . ss msgs k ) ) )
        = k + k 1
    }
    : b _6 ( json_obj_set conv `messages` arr )
    : String cwd ?? ( env_cwd ) { T c → c F _ → ( string_from `.` ) }
    : Json meta ( json_obj_new )
    : b _m1 ( json_obj_set meta `version` ( json_int 1 ) )
    : b _m2 ( json_obj_set meta `id` ( json_str_lit ( string_data . ss sid ) ) )
    : b _m3 ( json_obj_set meta `cwd` ( json_str_lit ( string_data cwd ) ) )
    : b _m4 ( json_obj_set meta `model` ( json_str_lit ( string_data . . ss cfg model ) ) )
    : b _m5 ( json_obj_set meta `title` ( json_str_lit ( string_data . ss title ) ) )
    : b _m6 ( json_obj_set meta `created` ( json_int . ss created ) )
    : b _m7 ( json_obj_set meta `updated` ( json_int now ) )
    : b _m8 ( json_obj_set meta `messages` ( json_int - ( vec_len [Json] . ss msgs ) 1 ) )
    // the session on, else the saved one kept until /remote is turned off:
    // a server away now may have it again the next time
    ?? ( remote_ident ) {
        T r → { : b _m9 ( json_obj_set meta `remote` r ) }
        F → {
            ? > ( string_len . ss remote_keep ) 0 {
                ?? ( json_parse ( string_data . ss remote_keep ) ) { T r → { : b _m10 ( json_obj_set meta `remote` r ) } F _ → {} }
            } {}
        }
    }
    : String why ( saved_write ( string_data . ss sid ) meta conv )
    = . ss save_bad > ( string_len why ) 0
    ? & > ( string_len why ) 0 ! . ss save_warned {
        = . ss save_warned T
        ( nurl_eprint `ncode: the conversation is not saved (` )
        ( nurl_eprint ( string_data why ) )
        ( nurl_eprint `)\n` )
    } {}
    ( locked_set [String] g_again ( __again_line ss ) )
}

// Take the saved conversation `id` up again: its meta, or F (said why).
// The saved conversation `id`, read whole — {meta, conv} — or F, and why
// said. ncode reads it before stdin or a server: a wrong id ends it at once.
@ __saved_open s id → ?Json {
    ? == ( nurl_str_len id ) 0 {
        ( nurl_eprint `ncode: --resume takes a saved conversation's id (--sessions lists them)
` )
        ^ @ ?Json { F }
    } {}
    ? ( saved_id_ok id ) {} {
        ( nurl_eprint `ncode: ` )
        ( nurl_eprint id )
        ( nurl_eprint ` is not a saved conversation's id (--sessions lists them)\n` )
        ^ @ ?Json { F }
    }
    ?? ( saved_meta id ) {
        T meta → {
            ?? ( saved_conv id ) {
                T conv → {
                    : Json o ( json_obj_new )
                    : b _1 ( json_obj_set o `meta` meta )
                    : b _2 ( json_obj_set o `conv` conv )
                    ^ @ ?Json { T o }
                }
                F → {
                    ( nurl_eprint `ncode: the saved conversation ` )
                    ( nurl_eprint id )
                    ( nurl_eprint ` cannot be read\n` )
                    ^ @ ?Json { F }
                }
            }
        }
        F → {
            ( nurl_eprint `ncode: no saved conversation ` )
            ( nurl_eprint id )
            ( nurl_eprint ` (--sessions lists them)\n` )
            ^ @ ?Json { F }
        }
    }
}

// The session takes up conversation `id`, as __saved_open read it: its
// messages, summary and counts. Its meta.
@ session_resume inout Session ss s id Json got → Json {
    : Json meta ?? ( json_obj_get got `meta` ) { T m → ( json_clone m ) F → ( json_obj_new ) }
    : Json conv ?? ( json_obj_get got `conv` ) { T c → ( json_clone c ) F → ( json_obj_new ) }
    = . ss sid ( string_from id )
    = . ss title ( saved_str meta `title` )
    = . ss created ( saved_int meta `created` )
    = . ss summary ( saved_str conv `summary` )
    = . ss compressed ( saved_int conv `compressed` )
    = . ss prompt_tokens ( saved_int conv `prompt_tokens` )
    = . ss completion_tokens ( saved_int conv `completion_tokens` )
    = . ss msgs ( vec_new [Json] )
    ( vec_push [Json] . ss msgs ( openai_msg `system` ( string_data ( __system_now ss ) ) ) )
    ?? ( json_obj_get conv `messages` ) {
        T arr → {
            : ~ i k 0
            ~ < k ( json_arr_len arr ) {
                ?? ( json_arr_get arr k ) { T m → { ( vec_push [Json] . ss msgs ( json_clone m ) ) } F → {} }
                = k + k 1
            }
        }
        F → {}
    }
    = . ss ctx_tokens ( __ctx_estimate . ss msgs )
    = . ss ctx_est T
    ( __ctx_counted ss )
    : String cwd ?? ( env_cwd ) { T c → c F _ → ( string_from `.` ) }
    : String was ( saved_str meta `cwd` )
    ? == 0 ( nurl_str_eq ( string_data was ) ( string_data cwd ) ) {
        ( nurl_eprint `ncode: this conversation was held in ` )
        ( nurl_eprint ( string_data was ) )
        ( nurl_eprint `; it goes on here, in ` )
        ( nurl_eprint ( string_data cwd ) )
        ( nurl_eprint `\n` )
    } {}
    ^ meta
}

// A taken-up conversation, shown where it left off: its last request and
// the last answer to it.
@ __show_resumed Session ss → v {
    : ~ i lu -1
    : ~ i la -1
    : ~ i k 1
    ~ < k ( vec_len [Json] . ss msgs ) {
        : Json m ( vec_at [Json] . ss msgs k )
        : String role ( saved_str m `role` )
        ? != 0 ( nurl_str_eq ( string_data role ) `user` ) { = lu k } {}
        ? & != 0 ( nurl_str_eq ( string_data role ) `assistant` ) > ( string_len ( string_trim ( img_msg_text m ) ) ) 0 { = la k } {}
        = k + k 1
    }
    ( ui_dim . ss ui )
    ( nurl_print `taken up again: ` )
    ( nurl_print ( string_data . ss sid ) )
    ( nurl_print ` · ` )
    ( nurl_print ( nurl_str_int - ( vec_len [Json] . ss msgs ) 1 ) )
    ( nurl_print ` messages` )
    ? > . ss compressed 0 { ( nurl_print `, compressed before` ) } {}
    ( nurl_print `\n` )
    ? >= lu 0 {
        ( nurl_print `› ` )
        ( nurl_print ( string_data ( saved_title ( string_data ( img_msg_text ( vec_at [Json] . ss msgs lu ) ) ) ) ) )
        ( nurl_print `\n` )
    } {}
    ( ui_reset . ss ui )
    ? > la lu {
        ( nurl_print ( string_data ( string_trim ( img_msg_text ( vec_at [Json] . ss msgs la ) ) ) ) )
        ( nurl_print `\n` )
    } {}
    ( nurl_print `\n` )
}

// This directory's saved conversations, newest first (--sessions).
@ __list_saved → i {
    : String cwd ?? ( env_cwd ) { T c → c F _ → ( string_from `.` ) }
    : ( Vec Json ) l ( saved_list ( string_data cwd ) )
    ? == ( vec_len [Json] l ) 0 {
        ( nurl_print `no saved conversations in this directory\n` )
        ^ 0
    } {}
    : ~ i k 0
    ~ < k ( vec_len [Json] l ) {
        : Json m ( vec_at [Json] l k )
        ( nurl_print ( string_data ( saved_str m `id` ) ) )
        ( nurl_print `  ` )
        ( nurl_print ( string_data ( time_format ( time_local / ( saved_int m `updated` ) 1000 ) `%F %R` ) ) )
        ( nurl_print `  ` )
        ( nurl_print ( nurl_str_int ( saved_int m `messages` ) ) )
        ( nurl_print ` msgs  ` )
        ( nurl_print ( string_data ( saved_str m `title` ) ) )
        ( nurl_print `\n` )
        = k + k 1
    }
    ( nurl_print `ncode --resume ID takes one up again; ncode --continue the newest\n` )
    ^ 0
}

// ── Images (images.nu) ──────────────────────────────────────────────

// T when `path` is named as a PNG or JPEG is.
@ __img_named s path → b {
    : String lo ( string_to_lower ( string_from path ) )
    ^ | | ( string_ends_with lo `.png` ) ( string_ends_with lo `.jpg` ) ( string_ends_with lo `.jpeg` )
}

// The text the model gets for an image it is not given: plain, so it
// cannot answer as if it had seen it.
@ __img_not_given s name s why → String {
    : String t ( string_from `[image: ` )
    ( string_push_str t name )
    ( string_push_str t ` — its pixels were not given to you: ` )
    ( string_push_str t why )
    ( string_push_str t `; you cannot see it]` )
    ^ t
}

: s IMG_REFUSED `the server or its model does not take images`

// read_file of a PNG or JPEG: the image goes to the model after this
// round's tool results (run_turns); F for any other file (read as text).
@ __read_image inout Session ss Json a → ?ToolOut {
    : s path ( arg_str a `path` )
    ? ( __img_named path ) {} { ^ @ ?ToolOut { F } }
    ?? ( read_file_bytes path ) {
        T b → {
            ? == 0 ( nurl_str_len ( img_mime b ) ) { ^ @ ?ToolOut { F } } {}
            ?? ( img_of path b ) {
                T im → {
                    : String t ( string_from path )
                    ( string_push_str t ` is an image (` )
                    ( string_push_str t ( string_data . im mime ) )
                    ( string_push_str t `, ` )
                    ( string_push_int t ( img_kib im ) )
                    ( string_push_str t ` KiB)` )
                    ? == . ss vision -1 {
                        ( string_push_str t `. ` )
                        ( string_push_str t IMG_REFUSED )
                        ( string_push_str t `, so its pixels cannot be shown to you: you cannot see it.` )
                        ^ @ ?ToolOut { T ( tool_ok ( string_data t ) ) }
                    } {}
                    ( string_push_str t `: it is shown to you in the message that follows these tool results.` )
                    ( vec_push [Img] . ss round im )
                    ^ @ ?ToolOut { T ( tool_ok ( string_data t ) ) }
                }
                F e → { ^ @ ?ToolOut { T ( tool_fail ( string_data e ) ) } }
            }
        }
        F e → { ^ @ ?ToolOut { T ( tool_fail2 `cannot read the file: ` ( io_err_msg e ) ) } }
    }
}

// T when a message of the conversation holds an image.
@ __msgs_have_images ( Vec Json ) msgs → b {
    : ~ i k 0
    ~ < k ( vec_len [Json] msgs ) { ? ( img_has ( vec_at [Json] msgs k ) ) { ^ T } {} = k + k 1 }
    ^ F
}

// The server refused a request with images in it as malformed (400, 415
// or 422 — what servers answer an image part they do not take): from now
// on the conversation holds none — each is named instead, with a note that
// the model was not given it — and the user is told.
@ __img_refused inout Session ss → v {
    = . ss vision -1
    : ~ ( Vec Json ) out ( vec_new [Json] )
    : ~ i k 0
    ~ < k ( vec_len [Json] . ss msgs ) {
        ( vec_push [Json] out ( img_strip ( vec_at [Json] . ss msgs k ) IMG_REFUSED ) )
        = k + k 1
    }
    = . ss msgs out
    : String m ( string_from `(the server did not take the image: ` )
    ( string_push_str m ( string_data ( __first_line ( string_data . ss req_err ) 160 ) ) )
    ( string_push_str m ` — images are left out of this conversation, and the model is told it cannot see them)` )
    ( ui_err . ss ui )
    ( nurl_print ( string_data m ) )
    ( nurl_print `\n` )
    ( ui_reset . ss ui )
    ( remote_note ( string_data m ) )
}

// Images attached for the next message: `ims` the ones to send — none
// when the server does not take them (`text` then names each instead).
@ __img_take inout Session ss inout String text → ( Vec Img ) {
    : ~ ( Vec Img ) ims ( vec_new [Img] )
    : ~ i j 0
    ~ < j ( vec_len [Img] . ss pend ) { ( vec_push [Img] ims ( img_copy ( vec_at [Img] . ss pend j ) ) ) = j + j 1 }
    = . ss pend ( vec_new [Img] )
    ? | == 0 ( vec_len [Img] ims ) != . ss vision -1 { ^ ims } {}
    : ~ i k 0
    ~ < k ( vec_len [Img] ims ) {
        ? > ( string_len text ) 0 { ( string_push_str text `\n\n` ) } {}
        ( string_push_str text ( string_data ( __img_not_given ( string_data . ( vec_at [Img] ims k ) name ) IMG_REFUSED ) ) )
        = k + k 1
    }
    ( ui_err . ss ui )
    ( nurl_print `(the image(s) were not sent: ` )
    ( nurl_print IMG_REFUSED )
    ( nurl_print `)\n` )
    ( ui_reset . ss ui )
    ^ ( vec_new [Img] )
}

// /image PATH (and --image): attached to the next message.
@ __img_attach inout Session ss s path → b {
    ? == . ss vision -1 {
        ( ui_err . ss ui )
        ( nurl_print `not attached: ` )
        ( nurl_print IMG_REFUSED )
        ( nurl_print `\n` )
        ( ui_reset . ss ui )
        ^ F
    } {}
    ?? ( img_load path ) {
        T im → {
            ( ui_dim . ss ui )
            ( nurl_print `attached ` )
            ( nurl_print ( string_data . im name ) )
            ( nurl_print ` (` )
            ( nurl_print ( nurl_str_int ( img_kib im ) ) )
            ( nurl_print ` KiB) — it goes with your next message\n` )
            ( ui_reset . ss ui )
            ( vec_push [Img] . ss pend im )
            ^ T
        }
        F e → {
            ( ui_err . ss ui )
            ( nurl_print ( string_data e ) )
            ( nurl_print `\n` )
            ( ui_reset . ss ui )
            ^ F
        }
    }
}

// The heads ([{name, mime, size}], JSON) of the images attached here,
// for a /remote browser's transcript; "" when there are none.
@ __img_heads ( Vec Img ) ims → String {
    ? == 0 ( vec_len [Img] ims ) { ^ ( string_new ) } {}
    : Json a ( json_arr_new )
    : ~ i k 0
    ~ < k ( vec_len [Img] ims ) {
        : Img im ( vec_at [Img] ims k )
        : Json f ( json_obj_new )
        ( json_obj_set f `name` ( json_str_lit ( string_data . im name ) ) )
        ( json_obj_set f `mime` ( json_str_lit ( string_data . im mime ) ) )
        ( json_obj_set f `size` ( json_int ( vec_len [u] . im bytes ) ) )
        ( json_arr_push a f )
        = k + k 1
    }
    ^ ( json_stringify a )
}

// A /remote browser's files: each image (its head says `image`) fetched
// from the server and attached; one that cannot be is named in `text`,
// with a note that the model is not given it.
@ __img_remote inout Session ss s files inout String text → v {
    ? == ( nurl_str_len files ) 0 { ^ } {}
    ?? ( json_parse files ) {
        T a → {
            : ~ i k 0
            ~ < k ( json_arr_len a ) {
                ?? ( json_arr_get a k ) {
                    T f → {
                        : b isimg ?? ( json_obj_get f `image` ) { T v → ( json_bool_val v ) F → F }
                        ? isimg {
                            : String nm ( saved_str f `name` )
                            : i fid ?? ( json_obj_get f `id` ) { T v → ( json_as_int v ) F → -1 }
                            : ~ String why ( string_new )
                            ? == . ss vision -1 { = why ( string_from IMG_REFUSED ) } {
                                ?? ( remote_file fid ) {
                                    T b → {
                                        ?? ( img_of ( string_data nm ) b ) {
                                            T im → { ( vec_push [Img] . ss pend im ) }
                                            F e → { = why e }
                                        }
                                    }
                                    F e → {
                                        = why ( string_from `it could not be fetched from the server (` )
                                        ( string_push_str why ( string_data e ) )
                                        ( string_push_str why `)` )
                                    }
                                }
                            }
                            ? > ( string_len why ) 0 {
                                ? > ( string_len text ) 0 { ( string_push_str text `\n\n` ) } {}
                                ( string_push_str text ( string_data ( __img_not_given ( string_data nm ) ( string_data why ) ) ) )
                            } {}
                        } {}
                    }
                    F → {}
                }
                = k + k 1
            }
        }
        F _ → {}
    }
}

// Run one tool call; its result goes into the conversation.
@ run_call inout Session ss Json call i n → v {
    : ~ String id ( string_from ( openai_call_id call ) )
    ? == ( string_len id ) 0 {
        = id ( string_from `call_` )
        ( string_push_int id n )
    } {}
    : String name ( string_from ( openai_call_name call ) )
    : String raw ( string_from ( openai_call_args call ) )
    : String callln ( __call_line ( string_data name ) ( string_data raw ) )
    : String dn ( string_from `running ` )
    ( string_push_str dn ( string_data callln ) )
    ( remote_doing ( string_data dn ) )
    ( ui_tool . ss ui )
    ( nurl_print `● ` )
    ( nurl_print ( string_data ( __call_line ( string_data name ) ( string_data raw ) ) ) )
    ( ui_reset . ss ui )
    ( nurl_print `\n` )
    ( flush )
    // (stopped from the browser since the turn last looked: the call is
    // not made — the model told so, as every call is answered)
    ? ( remote_stop_asked ) {
        ( ui_err . ss ui )
        ( nurl_print `  ⎿ (not run: stopped from the browser)\n` )
        ( ui_reset . ss ui )
        ( vec_push [Json] . ss msgs ( openai_msg_tool ( string_data id ) `Error: stopped from the browser before this call ran` ) )
        // (and the browser's transcript has it, as it has every call)
        ? ( remote_on ) { ( remote_tool ( string_data callln ) ( string_data name ) ( string_data raw ) `not run: stopped from the browser` `stopped from the browser before this call ran` T ) } {}
        ^
    } {}
    // arguments the model wrote: a JSON object, or nothing
    : String src ? == ( string_len raw ) 0 ( string_from `{}` ) ( string_clone raw )
    : ToolOut out ?? ( json_parse ( string_data src ) ) {
        T a → {
            : ?ToolOut iout ? ( nurl_str_eq ( string_data name ) `read_file` ) ( __read_image ss a ) @ ?ToolOut { F }
            ?? iout { T io → io F → {
                    ? ( is_builtin ( string_data name ) ) {
                        ( builtin_run . ss ctx ( string_data name ) a )
                    } {
                        ?? ( mcp_hub_call . ss hub ( string_data name ) a ( VERSION ) ) {
                            T o → o
                            F → ( tool_fail2 `no such tool: ` ( string_data name ) )
                        }
                    }
                } }
        }
        F _ → ( tool_fail `the arguments are not a valid JSON object: write them as JSON` )
    }
    ? . out is_error { ( ui_err . ss ui ) } { ( ui_dim . ss ui ) }
    ( nurl_print `  ⎿ ` )
    : String rline ( __result_line ( string_data . out text ) )
    ( nurl_print ( string_data rline ) )
    ( ui_reset . ss ui )
    ( nurl_print `\n` )
    ? ( remote_on ) {
        : String full ( string_from ( string_data . out text ) )
        : String cut ? > ( string_len full ) 8000 ( string_substr full 0 8000 ) full
        ( remote_tool ( string_data callln ) ( string_data name ) ( string_data raw ) ( string_data rline ) ( string_data cut ) . out is_error )
    } {}
    : String body ? . out is_error ( string_from `Error: ` ) ( string_new )
    ( string_push_str body ( string_data . out text ) )
    ( vec_push [Json] . ss msgs ( openai_msg_tool ( string_data id ) ( string_data body ) ) )
}

// One model round trip, streamed to the terminal; the reply, or F (the
// error printed) when there is none.
@ ask_model inout Session ss → ?Json {
    = . ss req_err ( string_new )
    : Json req ( openai_request ( string_data . . ss cfg model ) . ss msgs . ss tools )
    ? > . . ss cfg max_tokens 0 { ( json_obj_set req `max_tokens` ( json_int . . ss cfg max_tokens ) ) } {}
    ? >= . . ss cfg temperature 0.0 { ( json_obj_set req `temperature` ( json_float . . ss cfg temperature ) ) } {}
    // (a /remote session's request says so: the server it is sent to, if
    // it is that session's, stops it when the browser asks)
    ( __rem_mark ss )
    ( remote_doing `waiting for the model (it reads the conversation)` )
    : ~ OpenAIStream st ?? ( openai_chat_stream . ss api req ) {
        T v → v
        F e → {
            ? ( __is_overflow e ) {
                // (run_turns compresses the conversation and asks again)
                = . ss overflow T
                ^ @ ?Json { F }
            } {}
            // (what a server says of an image it does not take: the
            // request refused as malformed — 400, 415 or 422)
            : i est . e status
            ? | | == est 400 == est 415 == est 422 { = . ss req_err ( openai_err_text e ) } {}
            ( ui_err . ss ui )
            ( nurl_print `error: ` )
            ( nurl_print ( string_data ( openai_err_text e ) ) )
            ( ui_reset . ss ui )
            ( nurl_print `\n` )
            ( remote_error ( string_data ( openai_err_text e ) ) )
            ^ @ ?Json { F }
        }
    }
    // what streams, for a /remote session's browser
    : b mirror ( remote_on )
    : ~ String said ( string_new )
    : ~ String mused ( string_new )
    : ~ i shown 0
    : ~ Pen thought ( pen_new )
    : ~ Pen answer ( pen_new )
    : ~ b thinking F  // the dim reasoning text is being printed
    : ~ b noted F  // the "thinking…" placeholder is on screen
    : ~ b answering F
    ~ ( openai_stream_next st ) {
        ? ( remote_stop_asked ) { break } {}
        ? answering {} { ( remote_doing `the model is answering` ) = answering T }
        : s th ( openai_stream_thought st )
        ? ( __has_words th ) {
            ? . . ss cfg show_thinking {
                ? thinking {} { ( ui_dim . ss ui ) = thinking T }
                ( pen_put thought th )
            } {
                ? | noted . answer started {} {
                    ( ui_dim . ss ui )
                    ( nurl_print `thinking…` )
                    ( ui_reset . ss ui )
                    ? . . ss ui tty {} { ( nurl_print `\n` ) }
                    = noted T
                }
            }
        } {
            ? thinking { ( pen_put thought th ) } {}
        }
        : s tx ( openai_stream_text st )
        ? ( __has_words tx ) {
            ? thinking {
                ( ui_reset . ss ui )
                ( nurl_print `\n\n` )
                = thinking F
            } {}
            ? & noted . . ss ui tty { ( ui_wipe_line . ss ui ) = noted F } {}
        } {}
        ( pen_put answer tx )
        ( flush )
        ? mirror {
            ( string_push_str said tx )
            ( string_push_str mused th )
            : i now ( now_ms )
            ? > - now shown 150 {
                ( remote_live ( string_data said ) ( string_data mused ) )
                = shown now
            } {}
        } {}
    }
    ? mirror {
        ( remote_live `` `` )
        ? | > ( string_len ( string_trim said ) ) 0 > ( string_len ( string_trim mused ) ) 0 {
            ( remote_reply ( string_data ( string_trim said ) ) ( string_data ( string_trim mused ) ) )
        } {}
    } {}
    ? thinking {
        ( ui_reset . ss ui )
        ( nurl_print ? . answer started `\n` `\n\n` )
    } {}
    ? & noted . . ss ui tty { ( ui_wipe_line . ss ui ) } {}
    ? . answer started { ( nurl_print `\n` ) } {}
    ? ( openai_stream_failed st ) {
        ( remote_error ( openai_stream_error st ) )
        ( ui_err . ss ui )
        ( nurl_print `error: ` )
        ( nurl_print ( openai_stream_error st ) )
        ( ui_reset . ss ui )
        ( nurl_print `\n` )
        ^ @ ?Json { F }
    } {}
    : Json r ( openai_stream_reply st )
    // (an image went and an answer came: the server takes them)
    ? & == . ss vision 0 ( __msgs_have_images . ss msgs ) { = . ss vision 1 } {}
    : i pt ( openai_prompt_tokens r )
    : i ct ( openai_completion_tokens r )
    = . ss prompt_tokens + . ss prompt_tokens pt
    = . ss completion_tokens + . ss completion_tokens ct
    // how full the context is: the server's count, else an estimate
    = . ss ctx_tokens ? > + pt ct 0 + pt ct + ( __ctx_estimate . ss msgs ) / + ( string_len ( json_stringify r ) ) 3 4
    = . ss ctx_est == + pt ct 0
    // (the count takes in the reply, which the caller keeps next)
    = . ss ctx_msgs + ( vec_len [Json] . ss msgs ) 1
    ? & == . ss n_ctx 0 < . ss win_tries 3 { : i _w ( __ctx_window ss T ) } {}
    ( __push_tokens ss )
    ^ @ ?Json { T r }
}

// ── The context: how full it is, and compressing it ─────────────────

// A rough count when the server sent no usage: a token ≈ 4 bytes.
@ __ctx_estimate ( Vec Json ) msgs → i {
    : ~ i n 0
    : ~ i k 0
    ~ < k ( vec_len [Json] msgs ) {
        = n + n ( img_msg_bytes ( vec_at [Json] msgs k ) )
        = k + k 1
    }
    ^ / + n 3 4
}

@ __push_tokens Session ss → v {
    ( remote_tokens ( __ctx_now ss 0 ) ( __ctx_now_est ss ) . ss prompt_tokens . ss completion_tokens ( __ctx_known ss ) . ss compressed )
}

// How full the context is now: the last count, the messages added since
// it (tool results, a user's turn) estimated, and `extra` bytes about to
// be added.
@ __ctx_now Session ss i extra → i {
    : ~ i n 0
    : ~ i k ? > . ss ctx_msgs ( vec_len [Json] . ss msgs ) ( vec_len [Json] . ss msgs ) . ss ctx_msgs
    ? == . ss ctx_tokens 0 { = k 0 } {}
    ~ < k ( vec_len [Json] . ss msgs ) {
        = n + n ( img_msg_bytes ( vec_at [Json] . ss msgs k ) )
        = k + k 1
    }
    ^ + . ss ctx_tokens / + + n extra 3 4
}

// … and whether that is (in part) an estimate.
@ __ctx_now_est Session ss → b {
    ^ | | . ss ctx_est == . ss ctx_tokens 0 < . ss ctx_msgs ( vec_len [Json] . ss msgs )
}

// The count is the conversation as it is now (after a reply is kept, or
// it was compressed).
@ __ctx_counted inout Session ss → v { = . ss ctx_msgs ( vec_len [Json] . ss msgs ) }

// The context window, as far as it is known (0: not).
@ __ctx_known Session ss → i {
    ? > . . ss cfg context_window 0 { ^ . . ss cfg context_window } {}
    ^ . ss n_ctx
}

@ __ctx_field Json m → i {
    ?? ( json_obj_get m `context_length` ) { T v → { ^ ( json_as_int v ) } F → {} }
    ?? ( json_obj_get m `max_model_len` ) { T v → { ^ ( json_as_int v ) } F → {} }
    ?? ( json_obj_get m `context_window` ) { T v → { ^ ( json_as_int v ) } F → {} }
    ^ 0
}

// The model's context window: the config's context_window, else what the
// server's /models says of the model (context_length, max_model_len or
// context_window — nurllama tells it once the model is loaded, so it is
// asked again after a reply, three times at most: `after_reply` counts
// those; a look before, by /tokens or /remote, takes none of them); 0
// when nobody says.
@ __ctx_window inout Session ss b after_reply → i {
    ? > . . ss cfg context_window 0 { ^ . . ss cfg context_window } {}
    ? > . ss n_ctx 0 { ^ . ss n_ctx } {}
    ? after_reply {
        ? >= . ss win_tries 3 { ^ 0 } {}
        = . ss win_tries + . ss win_tries 1
    } {}
    : ~ String u ( string_clone . . ss cfg base_url )
    ? ( string_ends_with u `/` ) { = u ( string_substr u 0 - ( string_len u ) 1 ) } {}
    ( string_push_str u `/models` )
    : String key ( config_api_key . ss cfg )
    : String h ( string_new )
    ? > ( string_len key ) 0 {
        ( string_push_str h `Authorization: Bearer ` )
        ( string_push_str h ( string_data key ) )
        ( string_push_str h `\r\n` )
    } {}
    : ~ i found 0
    ?? ( http_request_to `GET` ( string_data u ) `` ( string_data h ) 10000 5000 ) {
        T r → {
            ? == ( http_status r ) 200 {
                ?? ( json_parse ( http_body_str r ) ) {
                    T j → {
                        ?? ( json_obj_get j `data` ) {
                            T arr → {
                                : ~ i k 0
                                ~ < k ( json_arr_len arr ) {
                                    ?? ( json_arr_get arr k ) {
                                        T m → {
                                            : String id ?? ( json_obj_get m `id` ) { T v → ( string_from ( json_str_data v ) ) F → ( string_new ) }
                                            ? ( string_eq id . . ss cfg model ) { = found ( __ctx_field m ) } {}
                                        }
                                        F → {}
                                    }
                                    = k + k 1
                                }
                            }
                            F → {}
                        }
                    }
                    F _ → {}
                }
            } {}
        }
        F _ → {}
    }
    = . ss n_ctx found
    ^ found
}

// The request failed because the conversation does not fit the context.
@ __is_overflow OpenAIErr e → b {
    ? != . e status 400 { ^ F } {}
    : String m ( string_to_lower . e message )
    ^ | ( string_contains m `context` ) ( string_contains m `too long` )
}

// Time to compress: auto_compress % of a known context is full, counting
// what was added since the last reply and `extra` bytes about to be.
@ __should_compress Session ss i extra → b {
    : i win ( __ctx_known ss )
    ? | | == . . ss cfg auto_compress 0 == win 0 <= ( vec_len [Json] . ss msgs ) 2 { ^ F } {}
    ^ >= * ( __ctx_now ss extra ) 100 * win . . ss cfg auto_compress
}

@ __compress_ask → s {
    ^ `Write a summary of this conversation so far, for yourself: the conversation will be replaced by it, and you will carry on from the summary alone. Include the user's requests and goals (their exact words where they matter), what was decided and why, the files read or changed (paths) and what in them matters, the commands run and what they showed, what is done, what remains, and the next step. Keep exact names, paths, numbers and error messages. Call no tools; write only the summary.`
}

// `c` cut to `max` bytes (its start and its end), F when it fits.
@ __cut_text s c0 i max → ?String {
    : String c ( string_from c0 )
    ? > ( string_len c ) max {} { ^ @ ?String { F } }
    : String t ( string_substr c 0 / max 2 )
    ( string_push_str t `\n…(cut)…\n` )
    ( string_push_str t ( string_data ( string_substr c - ( string_len c ) / max 4 / max 4 ) ) )
    ^ @ ?String { T t }
}

// `msgs` with each message's text cut to `max` bytes (its start and its
// end): long tool results are what fills a context. A message with images
// keeps them; its text parts are cut.
@ __msgs_cut ( Vec Json ) msgs i max → ( Vec Json ) {
    : ~ ( Vec Json ) out ( vec_new [Json] )
    : ~ i k 0
    ~ < k ( vec_len [Json] msgs ) {
        : Json m ( json_clone ( vec_at [Json] msgs k ) )
        : ~ ? String cut @ ?String { F }
        : ~ ? Json parts @ ?Json { F }
        ?? ( json_obj_get m `content` ) {
            T v → {
                ? ( json_is_str v ) { = cut ( __cut_text ( json_str_data v ) max ) } {}
                ? ( json_is_arr v ) {
                    : Json arr ( json_arr_new )
                    : ~ b any F
                    : ~ i j 0
                    ~ < j ( json_arr_len v ) {
                        ?? ( json_arr_get v j ) {
                            T pt → {
                                : ~ b done F
                                ?? ( json_obj_get pt `text` ) {
                                    T tv → {
                                        ? ( json_is_str tv ) {
                                            ?? ( __cut_text ( json_str_data tv ) max ) {
                                                T t → {
                                                    : Json np ( json_clone pt )
                                                    ( json_obj_set np `text` ( json_str_lit ( string_data t ) ) )
                                                    ( json_arr_push arr np )
                                                    = any T
                                                    = done T
                                                }
                                                F → {}
                                            }
                                        } {}
                                    }
                                    F → {}
                                }
                                ? done {} { ( json_arr_push arr ( json_clone pt ) ) }
                            }
                            F → {}
                        }
                        = j + j 1
                    }
                    ? any { = parts @ ?Json { T arr } } {}
                } {}
            }
            F → {}
        }
        ?? cut { T t → { ( json_obj_set m `content` ( json_str_lit ( string_data t ) ) ) } F → {} }
        ?? parts { T a → { ( json_obj_set m `content` a ) } F → {} }
        ( vec_push [Json] out m )
        = k + k 1
    }
    ^ out
}

@ __is_tool_msg Json m → b {
    ?? ( json_obj_get m `role` ) { T v → { ^ != 0 ( nurl_str_eq ( json_str_data v ) `tool` ) } F → {} }
    ^ F
}

// `msgs` cut (__msgs_cut) and then, while they are more than `total`
// bytes, the oldest turns after the system prompt left out — a tool's
// result never without the call it answers.
@ __msgs_fit ( Vec Json ) msgs i max i total → ( Vec Json ) {
    : ~ ( Vec Json ) ms ( __msgs_cut msgs max )
    : ~ i bytes 0
    : ~ i k 0
    ~ < k ( vec_len [Json] ms ) {
        = bytes + bytes ( img_msg_bytes ( vec_at [Json] ms k ) )
        = k + k 1
    }
    : ~ b dropped F
    ~ & > bytes total > ( vec_len [Json] ms ) 2 {
        ?? ( vec_remove [Json] ms 1 ) { T m → { = bytes - bytes ( img_msg_bytes m ) } F → {} }
        = dropped T
        // (results whose call went go too)
        ~ & > ( vec_len [Json] ms ) 1 ( __is_tool_msg ( vec_at [Json] ms 1 ) ) {
            ?? ( vec_remove [Json] ms 1 ) { T m → { = bytes - bytes ( img_msg_bytes m ) } F → {} }
        }
    }
    ? dropped {
        : b _i ( vec_insert [Json] ms 1 ( openai_msg `user` `(The earliest turns of this conversation are left out here: they did not fit.)` ) )
    } {}
    ^ ms
}

// The model's summary of the conversation (each message cut to `max`
// bytes, all of them to `total`); its request's tokens are counted.
// The request about to go to the model says which /remote session and
// turn it is of (X-Ncode-Remote: ID:TURN): the server it is sent to, if it
// is that session's, stops it when the browser stops the turn — and no
// later turn's.
@ __rem_mark inout Session ss → v {
    : String rid ( string_new )
    ? ( remote_on ) {
        ( string_push_int rid ( remote_id ) )
        ( string_push_char rid 58 )
        ( string_push_int rid ( remote_turn ) )
    } {}
    : b _h ( openai_set_header . ss api `X-Ncode-Remote` ( string_data rid ) )
}

@ __summarize inout Session ss i max i total s focus → !String OpenAIErr {
    : ~ ( Vec Json ) ms ( __msgs_fit . ss msgs max total )
    : String ask ( string_from ( __compress_ask ) )
    ? > ( nurl_str_len focus ) 0 {
        ( string_push_str ask `\nGive most room to: ` )
        ( string_push_str ask focus )
    } {}
    ( vec_push [Json] ms ( openai_msg `user` ( string_data ask ) ) )
    // the same tools as ever (the prompt's start stays as the server has
    // it cached), but none to call
    : Json req ( openai_request ( string_data . . ss cfg model ) ms . ss tools )
    ? > ( vec_len [Json] . ss tools ) 0 { ( json_obj_set req `tool_choice` ( json_str_lit `none` ) ) } {}
    ( __rem_mark ss )
    ?? ( openai_chat . ss api req ) {
        T r → {
            = . ss prompt_tokens + . ss prompt_tokens ( openai_prompt_tokens r )
            = . ss completion_tokens + . ss completion_tokens ( openai_completion_tokens r )
            : ~ String t ( string_from ( openai_content r ) )
            ?? ( string_index_of t `</think>` ) {
                T at → { = t ( string_substr t + at 8 - ( string_len t ) + at 8 ) }
                F → {}
            }
            // (a summary cut short — the model's limit, or the server
            // stopping the request — is none: the conversation stays)
            ? != 0 ( nurl_str_eq ( openai_finish_reason r ) `length` ) { ^ @ !String OpenAIErr { T ( string_new ) } } {}
            ^ @ !String OpenAIErr { T ( string_trim t ) }
        }
        F e → { ^ @ !String OpenAIErr { F e } }
    }
}

// Replace the conversation with the model's summary of it (the system
// prompt, with the summary under it). `focus`: what the summary should
// keep most of; `why`: said on the transcript. T when it was done.
@ compress inout Session ss s focus s why → b {
    ? <= ( vec_len [Json] . ss msgs ) 1 {
        ( nurl_print `(nothing to compress yet)\n` )
        ^ F
    } {}
    : String dc ( string_from `compressing the conversation (` )
    ( string_push_str dc why )
    ( string_push_str dc `): the model writes a summary of it` )
    ( remote_doing ( string_data dc ) )
    // (the estimate counts what came after the last reply too)
    : i est ( __ctx_estimate . ss msgs )
    : i now ( __ctx_now ss 0 )
    : i before ? > now est now est
    ( ui_dim . ss ui )
    ( nurl_print `compressing the conversation (` )
    ( nurl_print why )
    ( nurl_print `)…` )
    ( ui_reset . ss ui )
    ( nurl_print `\n` )
    ( flush )
    : ~ ? String sum @ ?String { F }
    : ~ String err ( string_new )
    // whole first; too long for the model: the long messages cut, then
    // less and less of the oldest turns (the conversation itself stays
    // as it is until a summary comes)
    : ~ i max 1000000000
    : ~ i total 1000000000
    : ~ i tries 0
    : ~ b again T
    ~ & again ! ( remote_stop_asked ) {
        = again F
        = tries + tries 1
        ?? ( __summarize ss max total focus ) {
            T t → { = sum @ ?String { T t } }
            F e → {
                = err ( openai_err_text e )
                // (images the server refuses, as in run_turns: out, the
                // model told, and the summary asked again)
                : i est0 . e status
                ? & & & ! ( __is_overflow e ) < tries 6 == . ss vision 0 & | | == est0 400 == est0 415 == est0 422 ( __msgs_have_images . ss msgs ) {
                    = . ss req_err ( openai_err_text e )
                    ( __img_refused ss )
                    = again T
                } {}
                ? & ( __is_overflow e ) < tries 6 {
                    = again T
                    ? > max 4000 {
                        = max 4000
                    } {
                        // half of what was sent (a known context: half of it, in bytes)
                        : ~ i was 0
                        : ( Vec Json ) cur ( __msgs_fit . ss msgs max total )
                        : ~ i k 0
                        ~ < k ( vec_len [Json] cur ) {
                            = was + was ( img_msg_bytes ( vec_at [Json] cur k ) )
                            = k + k 1
                        }
                        = total / was 2
                        : i win ( __ctx_known ss )
                        ? & > win 0 < * win 2 total { = total * win 2 } {}
                        ? < max 2000 {} { = max 2000 }
                    }
                } {}
            }
        }
    }
    // (stopped from the browser while the summary was made: it is not
    // taken — the conversation stays as it was)
    ? ( remote_stop_asked ) { = sum @ ?String { F } } {}
    ?? sum {
        T t → {
            ? == ( string_len t ) 0 {} {
                = . ss summary ( string_clone t )
                = . ss msgs ( vec_new [Json] )
                ( vec_push [Json] . ss msgs ( openai_msg `system` ( string_data ( __system_now ss ) ) ) )
                = . ss ctx_tokens ( __ctx_estimate . ss msgs )
                = . ss ctx_est T
                ( __ctx_counted ss )
                = . ss compressed + . ss compressed 1
                : String note ( string_from `(conversation compressed: ~` )
                ( string_push_str note ( nurl_str_int before ) )
                ( string_push_str note ` → ~` )
                ( string_push_str note ( nurl_str_int . ss ctx_tokens ) )
                ( string_push_str note ` tokens)` )
                ( ui_dim . ss ui )
                ( nurl_print ( string_data note ) )
                ( ui_reset . ss ui )
                ( nurl_print `\n` )
                ( remote_note ( string_data note ) )
                ( __push_tokens ss )
                ^ T
            }
            = err ( string_from `the model gave no summary` )
        }
        F → {}
    }
    : String m ( string_from `could not compress the conversation: ` )
    ( string_push_str m ( string_data err ) )
    ( ui_err . ss ui )
    ( nurl_print ( string_data m ) )
    ( ui_reset . ss ui )
    ( nurl_print `\n` )
    ( remote_error ( string_data m ) )
    ^ F
}

// After a compression in the middle of a task: the model is to go on.
@ __carry_on inout Session ss → v {
    ( vec_push [Json] . ss msgs ( openai_msg `user` `(The conversation was compressed to fit the model's context: the summary is in the system prompt. Carry on with the task from where it leaves off.)` ) )
}

// Work on the conversation until the model answers without a tool call.
// T when it did.
// The browser's Stop came: the turn ends here, said on both sides.
@ __stopped inout Session ss → v {
    ( remote_stop_clear )
    ( ui_err . ss ui )
    ( nurl_print `\n(stopped from the browser)\n` )
    ( ui_reset . ss ui )
    ( remote_note `stopped from the browser` )
}

@ run_turns inout Session ss → b {
    : ~ i turn 0
    : ~ b retried F
    ~ < turn . . ss cfg max_turns {
        ? ( remote_stop_asked ) { ( __stopped ss ) ^ F } {}
        ? & > turn 0 ( __should_compress ss 0 ) {
            ? ( compress ss `` `the context is nearly full` ) { ( __carry_on ss ) } {}
        } {}
        // (stopped while the summary was made: no request after it)
        ? ( remote_stop_asked ) { ( __stopped ss ) ^ F } {}
        = . ss overflow F
        : ?Json got ( ask_model ss )
        ? ( remote_stop_asked ) {
            // (the text it got to — the browser saw it — is kept; the
            // calls it was writing are not)
            ?? got {
                T r → {
                    : String said ( string_trim ( string_from ( openai_content r ) ) )
                    ? > ( string_len said ) 0 { ( vec_push [Json] . ss msgs ( openai_msg `assistant` ( string_data said ) ) ) } {}
                }
                F → {}
            }
            ( __stopped ss )
            ^ F
        } {}
        ? & ! ( opt_is_some [Json] got ) & . ss overflow ! retried {
            // too long for the model: compressed, then asked again
            = retried T
            ? ( compress ss `` `it no longer fits the model's context` ) {
                ( __carry_on ss )
                continue
            } { ^ F }
        } {}
        // a request with images the server refused (it never took one):
        // the images out, the model told so, and asked again
        ? & & ! ( opt_is_some [Json] got ) ! . ss overflow & == . ss vision 0 & > ( string_len . ss req_err ) 0 ( __msgs_have_images . ss msgs ) {
            ( __img_refused ss )
            continue
        } {}
        ? ( opt_is_some [Json] got ) { = retried F } {}  // (a new overflow later may be compressed again)
        : Json r ?? got {
            T v → v
            F → {
                ? . ss overflow {
                    ( ui_err . ss ui )
                    ( nurl_print `error: the conversation does not fit the model's context, even compressed\n` )
                    ( ui_reset . ss ui )
                    ( remote_error `the conversation does not fit the model's context, even compressed` )
                } {}
                ^ F
            }
        }
        ( vec_push [Json] . ss msgs ( openai_msg_from_reply r ) )
        ( __ctx_counted ss )
        : ( Vec Json ) calls ( openai_tool_calls r )
        ? == ( vec_len [Json] calls ) 0 {
            ? != 0 ( nurl_str_eq ( openai_finish_reason r ) `length` ) {
                ( ui_err . ss ui )
                ( nurl_print `(the reply was cut at the token limit)\n` )
                ( ui_reset . ss ui )
            } {}
            ^ T
        } {}
        : ~ i k 0
        ~ < k ( vec_len [Json] calls ) {
            ( run_call ss ( vec_at [Json] calls k ) + * turn 100 k )
            = k + k 1
            // (stopped: the calls left are not made — each still answered,
            // as the model's request must be, with that it was stopped)
            ? ( remote_stop_asked ) {
                ~ < k ( vec_len [Json] calls ) {
                    : Json sc ( vec_at [Json] calls k )
                    ( vec_push [Json] . ss msgs ( openai_msg_tool ( openai_call_id sc ) `Error: stopped from the browser before this call ran` ) )
                    // (the browser's transcript has each of them too)
                    ? ( remote_on ) {
                        : String scl ( __call_line ( openai_call_name sc ) ( openai_call_args sc ) )
                        ( remote_tool ( string_data scl ) ( openai_call_name sc ) ( openai_call_args sc ) `not run: stopped from the browser` `stopped from the browser before this call ran` T )
                    } {}
                    = k + k 1
                }
                // (the images the calls that ran read go with their results,
                // as after any round; then said, and the turn over — before
                // any turn limit)
                ? > ( vec_len [Img] . ss round ) 0 {
                    ( vec_push [Json] . ss msgs ( img_user_msg `(The images read_file returned, as named in its results.)` . ss round ) )
                    = . ss round ( vec_new [Img] )
                } {}
                ( __stopped ss )
                ^ F
            } {}
        }
        // the images read_file returned, after the results that name them
        ? > ( vec_len [Img] . ss round ) 0 {
            ( vec_push [Json] . ss msgs ( img_user_msg `(The images read_file returned, as named in its results.)` . ss round ) )
            = . ss round ( vec_new [Img] )
        } {}
        ( session_save ss )
        = turn + turn 1
    }
    ( ui_err . ss ui )
    ( nurl_print `(stopped after ` )
    ( nurl_print ( nurl_str_int . . ss cfg max_turns ) )
    ( nurl_print ` model turns; raise --max-turns to let it go on)\n` )
    ( ui_reset . ss ui )
    ^ F
}

// ── Leaving: how to take the conversation up again ─────────────────

// A byte a shell word may hold unquoted: letters, digits, _ - . / : = @ + ,
// and % where it means nothing (POSIX sh; cmd.exe expands it)
@ __sh_safe i c → b {
    ? | | & >= c 97 <= c 122 & >= c 65 <= c 90 & >= c 48 <= c 57 { ^ T } {}
    ? == c 37 { ^ ! ( on_windows ) } {}
    ^ | | | | | | | | == c 95 == c 45 == c 46 == c 47 == c 58 == c 61 == c 64 == c 43 == c 44
}

// A word for the shell as it is, or quoted (POSIX '…', Windows "…").
@ __sh_word s w → String {
    : String t ( string_from w )
    : ~ b plain > ( string_len t ) 0
    : ~ i k 0
    ~ & plain < k ( string_len t ) {
        : i c ( string_get t k )
        = plain ( __sh_safe c )
        = k + k 1
    }
    ? plain { ^ t } {}
    ? ( on_windows ) {
        // cmd.exe: "…" around the rest, and each % outside the quotes as
        // ^% ("…"^%"…"): the caret escapes the % and the quote after it
        // opens the next part, and two %s anywhere in the line have a "
        // and a ^ between them — no variable has that name, nothing expands.
        // The program's argv (CommandLineToArgvW): backslashes right before
        // a quote ncode writes are doubled. (A value with a quote in it is
        // not written at all: __again_flags.)
        : String q ( string_from `"` )
        : ~ i bs 0
        : ~ i j 0
        ~ < j ( string_len t ) {
            : i c ( string_get t j )
            ? == c 92 { = bs + bs 1 } {
                : i nb ? == c 37 * bs 2 bs
                : ~ i r 0
                ~ < r nb { ( string_push_char q 92 ) = r + r 1 }
                = bs 0
                ? == c 37 { ( string_push_str q `"^%"` ) } {
                    ( string_push_char q c )
                }
            }
            = j + j 1
        }
        : ~ i r 0
        ~ < r * bs 2 { ( string_push_char q 92 ) = r + r 1 }
        ( string_push_str q `"` )
        ^ q
    } {}
    : String q ( string_from `'` )
    ( string_push_str q ( string_data ( string_replace t `'` `'\''` ) ) )
    ( string_push_str q `'` )
    ^ q
}

// The flags this run was given that `--resume` should be given again —
// where the model is and how ncode may act — not those of this run only
// (-p, --image, --continue, --resume, --remote).
@ __again_flags ArgParser p → ?String {
    : String a ( string_new )
    : ( Vec s ) bools ( vec_new [s] )
    ( vec_push [s] bools `dangerously-skip-permissions` )
    ( vec_push [s] bools `yes` )
    ( vec_push [s] bools `no-mcp` )
    ( vec_push [s] bools `show-thinking` )
    : ~ i k 0
    ~ < k ( vec_len [s] bools ) {
        : s f ( vec_at [s] bools k )
        ? ( args_present p f ) { ( string_push_str a ` --` ) ( string_push_str a f ) } {}
        = k + k 1
    }
    : ( Vec s ) vals ( vec_new [s] )
    ( vec_push [s] vals `base-url` )
    ( vec_push [s] vals `model` )
    ( vec_push [s] vals `api-key-env` )
    ( vec_push [s] vals `config` )
    ( vec_push [s] vals `mcp-config` )
    ( vec_push [s] vals `max-turns` )
    ( vec_push [s] vals `max-tokens` )
    ( vec_push [s] vals `temperature` )
    ( vec_push [s] vals `remote-url` )
    = k 0
    ~ < k ( vec_len [s] vals ) {
        : s f ( vec_at [s] vals k )
        ?? ( args_value p f ) {
            T v → {
                // (cmd.exe takes every " as the start or end of a quoted
                // part, whatever is before it: a value with one cannot be
                // written so that what follows it is safe)
                ? & ( on_windows ) ( string_contains v `"` ) { ^ @ ?String { F } } {}
                ( string_push_str a ` --` )
                ( string_push_str a f )
                ( string_push_str a ` ` )
                ( string_push_str a ( string_data ( __sh_word ( string_data v ) ) ) )
            }
            F → {}
        }
        = k + k 1
    }
    ^ @ ?String { T a }
}

// The command that takes this conversation up again with the same flags
// — "" while it is not saved (nothing asked yet, --no-save, a failed save).
@ __again_line Session ss → String {
    ? | | ! . . ss cfg save_sessions == ( string_len . ss sid ) 0 . ss save_bad { ^ ( string_new ) } {}
    ? & <= ( vec_len [Json] . ss msgs ) 1 == ( string_len . ss summary ) 0 { ^ ( string_new ) } {}
    : String l ( string_from `ncode` )
    ?? . ss again {
        T a → { ( string_push_str l ( string_data a ) ) }
        F → {}
    }
    ( string_push_str l ` --resume ` )
    ( string_push_str l ( string_data . ss sid ) )
    ?? . ss again {
        T _ → {}
        F → { ( string_push_str l `\n(this run's other flags left out: one of their values holds a ", which cmd.exe would not read as written)` ) }
    }
    ^ l
}

// The way back said, on stderr (a piped -p run's output stays the
// answer).
@ __say_line s line → v {
    ? == 0 ( nurl_str_len line ) { ^ } {}
    ( nurl_eprint `to go on with this conversation: ` )
    ( nurl_eprint line )
    ( nurl_eprint `\n` )
}

@ __say_again Session ss → v { ( __say_line ( string_data ( __again_line ss ) ) ) }

@ __sig_hit → b {
    : ( Vec s ) ns ( vec_new [s] )
    ( vec_push [s] ns `SIGINT` )
    ( vec_push [s] ns `SIGTERM` )
    ( vec_push [s] ns `SIGHUP` )
    : ~ i k 0
    ~ < k ( vec_len [s] ns ) {
        : i c ( signal_constant ( vec_at [s] ns k ) )
        ? & >= c 0 ( signal_pending c ) { ^ T } {}
        = k + k 1
    }
    ^ F
}

// SIGINT, SIGTERM and SIGHUP caught, and a thread that watches for them:
// one that comes — Ctrl-C in the middle of a turn, the terminal closed —
// ends ncode as before (130, as a shell reports Ctrl-C), now saying how
// to take the conversation up again; it was saved when the request was
// made, so only the unfinished reply is lost. (A blocked read retries
// across the signal: the main thread could not be the one to notice.)
@ __sig_watch → v {
    : ( @ v i ) h \ i sig → v {}
    : ( Vec s ) ns ( vec_new [s] )
    ( vec_push [s] ns `SIGINT` )
    ( vec_push [s] ns `SIGTERM` )
    ( vec_push [s] ns `SIGHUP` )
    : ~ i k 0
    ~ < k ( vec_len [s] ns ) {
        : i c ( signal_constant ( vec_at [s] ns k ) )
        ? >= c 0 { : i _r ( signal_install c h ) } {}
        = k + k 1
    }
    ?? ( thread_spawn \ → v {
        ~ T {
            ( sleep_ms 100 )
            ? ( __sig_hit ) {
                ( nurl_eprint `\n` )
                ( __say_line ( string_data ( locked_get [String] g_again ) ) )
                ( env_exit 130 )
            } {}
        }
    } ) {
        T t → { ( thread_detach t ) }
        F _ → {
            // (no watcher: the signals end ncode as they did, unsaid)
            = k 0
            ~ < k ( vec_len [s] ns ) {
                : i c ( signal_constant ( vec_at [s] ns k ) )
                ? >= c 0 { ( signal_clear c ) } {}
                = k + k 1
            }
        }
    }
}

@ ask inout Session ss s text0 → b {
    ( remote_stop_clear )
    : i _t ( remote_turn_next )
    ( remote_busy T )
    : ~ String text ( string_from text0 )
    // (the turn to come counts: compressed before it, it is kept whole —
    // and its images are taken after, as a refusal there leaves them: as
    // notes for the model)
    ? ( __should_compress ss + + ( string_len text ) 32 * IMG_EST_BYTES ( vec_len [Img] . ss pend ) ) {
        // (what was asked saved first — a turn stopped while the
        // summary is made keeps it — then out of what is summarised)
        // (with its images where the server takes them: they stay
        // pending for the turn itself)
        : ( Vec Img ) keep ? != . ss vision -1 ( vec_clone [Img] . ss pend ) ( vec_new [Img] )
        ( vec_push [Json] . ss msgs ( img_user_msg ( string_data text ) keep ) )
        ( session_save ss )
        : ?Json _p ( vec_pop [Json] . ss msgs )
        : b _c ( compress ss `` `the context is nearly full` )
    } {}
    : ( Vec Img ) ims ( __img_take ss text )
    ( vec_push [Json] . ss msgs ( img_user_msg ( string_data text ) ims ) )
    // (saved now: a turn stopped part way keeps what was asked)
    ( session_save ss )
    : b ok ( run_turns ss )
    ( session_save ss )
    ( remote_busy F )
    ^ ok
}

// ── Interactive ─────────────────────────────────────────────────────

@ __help → v {
    ( nurl_print `  /help          this help\n` )
    ( nurl_print `  /clear         start a new conversation (the one before stays saved: ncode --sessions)\n` )
    ( nurl_print `  /model [NAME]  show or change the model\n` )
    ( nurl_print `  /models        the models the server offers\n` )
    ( nurl_print `  /tools         the tools the model can use\n` )
    ( nurl_print `  /mcp [add NAME COMMAND ARGS… | add NAME URL | remove NAME]  the MCP servers (an added one is saved to your config)\n` )
    ( nurl_print `  /tokens        how full the context is, and the tokens used so far\n` )
    ( nurl_print `  /compress [FOCUS]  replace the conversation with the model's summary of it\n` )
    ( nurl_print `  /thinking [enable|disable]  show or hide the model's reasoning\n` )
    ( nurl_print `  /image PATH    attach a PNG or JPEG to your next message (/image alone lists them)\n` )
    ( nurl_print `  /remote [off]  follow and drive this session from a browser (a link to open), or stop\n` )
    ( nurl_print `  /exit          leave (or Ctrl-D)\n` )
}

@ __list_tools Session ss → v {
    : ~ i k 0
    ~ < k ( vec_len [Json] . ss tools ) {
        : Json t ( vec_at [Json] . ss tools k )
        ?? ( json_get t `function.name` ) {
            T n → { ( nurl_print `  ` ) ( nurl_print ( json_str_data n ) ) ( nurl_print `\n` ) }
            F → {}
        }
        = k + k 1
    }
}

// ── /mcp: the MCP servers, listed, added and removed ────────────────
//
// Typed at the prompt (`/mcp`, `/mcp add NAME COMMAND ARGS…`, `/mcp add
// NAME URL`, `/mcp remove NAME`) or asked for by a /remote browser (its
// MCP dialog: rin_next's "M…"), the same code runs. An added server is
// saved to the user's own config file (config_user_file, "mcpServers")
// and started at once: its tools are the model's from the next turn. One
// the browser adds is asked about first, as a tool is, unless tools act
// unasked (auto_yes, --yes): it may run a command on this machine.

// A line's words: white space apart, '…' or "…" one word.
@ __words String line → ( Vec String ) {
    : ~ ( Vec String ) out ( vec_new [String] )
    : ~ String cur ( string_new )
    : ~ b inw F
    : ~ i q 0  // the quote open (34 or 39), 0 none
    : ~ i k 0
    ~ < k ( string_len line ) {
        : i c ( string_get line k )
        ? > q 0 {
            ? == c q { = q 0 } { ( string_push_char cur c ) }
        } {
            ? | == c 34 == c 39 {
                = q c
                = inw T
            } {
                ? | == c 32 == c 9 {
                    ? inw {
                        ( vec_push [String] out ( string_clone cur ) )
                        = cur ( string_new )
                        = inw F
                    } {}
                } {
                    ( string_push_char cur c )
                    = inw T
                }
            }
        }
        = k + k 1
    }
    ? inw { ( vec_push [String] out ( string_clone cur ) ) } {}
    ^ out
}

// A server's name: 1 to 64 of [A-Za-z0-9_.-].
@ __mcp_name_ok s name → b {
    : i n ( nurl_str_len name )
    ? | == n 0 > n 64 { ^ F } {}
    : String t ( string_from name )
    : ~ i k 0
    ~ < k n {
        : i c ( string_get t k )
        ? | | & >= c 48 <= c 57 & >= c 65 <= c 90 | | & >= c 97 <= c 122 == c 95 | == c 45 == c 46 {} { ^ F }
        = k + k 1
    }
    ^ T
}

// The servers as a /remote browser's dialog shows them.
@ __mcp_state Session ss → Json {
    : Json o ( json_obj_new )
    ( json_obj_set o `servers` ( mcp_hub_json . ss hub ) )
    ( json_obj_set o `auto_yes` ( json_bool . . ss ctx auto_yes ) )
    ( json_obj_set o `file` ( json_str_lit ( string_data ( config_user_file ) ) ) )
    ^ o
}

@ __mcp_push Session ss → v {
    ? ( remote_on ) { ( remote_mcp ( string_data ( json_stringify ( __mcp_state ss ) ) ) ) } {}
}

// The tools the model is offered: the built-in ones, then the servers'.
@ __mcp_retool inout Session ss → v {
    : ~ ( Vec Json ) t ( builtin_tool_defs )
    ( mcp_hub_tool_defs . ss hub t )
    = . ss tools t
}

// What /mcp has to say: here, and in a /remote browser's transcript.
@ __mcp_say Session ss s text b err → v {
    ? err { ( ui_err . ss ui ) } {}
    ( nurl_print text )
    ? err { ( ui_reset . ss ui ) } {}
    ( nurl_print `\n` )
    ? ( remote_on ) { ? err { ( remote_error text ) } { ( remote_note text ) } } {}
}

// The user's config file with server `name` set to `ent` (F: taken out):
// "" when it is saved, else why not.
@ __mcp_save s name ? Json ent → String {
    : String uf ( config_user_file )
    ? == ( string_len uf ) 0 { ^ ( string_from `the system names no config directory to save it in` ) } {}
    // (read, changed and stored under the file's lock: config_user_update)
    ^ ( config_user_update ( string_data uf ) \ Json j → v { ( __mcp_set_server j name ent ) } )
}

// `j`'s "mcpServers" with server `name` set to `ent` (F: taken out), the
// others as they were.
@ __mcp_set_server Json j s name ? Json ent → v {
    : Json ms ( json_obj_new )
    ?? ( json_obj_get j `mcpServers` ) {
        T old → {
            ? ( json_is_obj old ) {
                : ( Vec String ) ks ( json_obj_keys old )
                : ~ i k 0
                ~ < k ( vec_len [String] ks ) {
                    : s kn ( string_data ( vec_at [String] ks k ) )
                    ? ( nurl_str_eq kn name ) {} {
                        ?? ( json_obj_get old kn ) { T e → { ( json_obj_set ms kn ( json_clone e ) ) } F → {} }
                    }
                    = k + k 1
                }
            } {}
        }
        F → {}
    }
    ?? ent { T e → { ( json_obj_set ms name ( json_clone e ) ) } F → {} }
    ( json_obj_set j `mcpServers` ms )
}

// Add server `name` (`ent`, as .mcp.json writes one); `web`: a /remote
// browser asks, and the user's answer decides unless tools act unasked.
@ __mcp_add inout Session ss s name Json ent b web → v {
    ? ( __mcp_name_ok name ) {} {
        // (shown escaped: a browser's name may hold what a terminal acts on)
        : String m ( string_from `mcp: '` )
        ( string_push_str m ( string_data ( mcp_escape name ) ) )
        ( string_push_str m `' is not a server name (1 to 64 of letters, digits, _ . -)` )
        ( __mcp_say ss ( string_data m ) T )
        ( __mcp_push ss )
        ^
    }
    : String bad ( mcp_entry_check ent )
    ? > ( string_len bad ) 0 {
        : String m ( string_from `mcp: '` )
        ( string_push_str m name )
        ( string_push_str m `' not added: ` )
        ( string_push_str m ( string_data bad ) )
        ( __mcp_say ss ( string_data m ) T )
        ( __mcp_push ss )
        ^
    } {}
    : String uf ( config_user_file )
    ? web {
        : String q ( string_from `The browser adds the MCP server '` )
        ( string_push_str q name )
        ( string_push_str q `', saved to ` )
        ( string_push_str q ( string_data uf ) )
        ( string_push_str q ` and started now:\n` )
        ( string_push_str q ( string_data ( mcp_entry_text ent `  ` ) ) )
        ? ( approve . ss ctx ( string_data q ) ) {} {
            : String m ( string_from `mcp: '` )
            ( string_push_str m name )
            ( string_push_str m `' not added (not allowed)` )
            ( __mcp_say ss ( string_data m ) F )
            ( __mcp_push ss )
            ^
        }
    } {}
    : String why ( __mcp_save name @ ?Json { T ( json_clone ent ) } )
    ? > ( string_len why ) 0 {
        : String m ( string_from `mcp: '` )
        ( string_push_str m name )
        ( string_push_str m `' not added: ` )
        ( string_push_str m ( string_data why ) )
        ( __mcp_say ss ( string_data m ) T )
        ( __mcp_push ss )
        ^
    } {}
    : String err ( mcp_hub_add . ss hub name ent `user` ( VERSION ) )
    ( __mcp_retool ss )
    : String m ( string_from `mcp: '` )
    ( string_push_str m name )
    ( string_push_str m `' saved to ` )
    ( string_push_str m ( string_data uf ) )
    ? > ( string_len err ) 0 {
        ( string_push_str m `, but it did not start: ` )
        ( string_push_str m ( string_data err ) )
    } {
        : i at ( mcp_hub_find . ss hub name )
        : i nt ? < at 0 0 ( vec_len [String] . ( vec_at [McpServer] . . ss hub servers at ) names )
        ( string_push_str m ` and started: ` )
        ( string_push_int m nt )
        ( string_push_str m ? == nt 1 ` tool, the model's from the next turn` ` tools, the model's from the next turn` )
    }
    ( __mcp_say ss ( string_data m ) > ( string_len err ) 0 )
    ( __mcp_push ss )
    ( session_save ss )
}

// Stop server `name` and take it out of the user's config file (a server
// another file names is stopped for this session only).
@ __mcp_remove inout Session ss s name → v {
    // (where the running one came from: the file it was read from, or
    // /mcp add — not what the files say now)
    : String from ( mcp_hub_source . ss hub name )
    : b running ( mcp_hub_remove . ss hub name )
    ( __mcp_retool ss )
    // (the name shown escaped, looked up as given)
    : String m ( string_from `mcp: '` )
    ( string_push_str m ( string_data ( mcp_escape name ) ) )
    ? | ! running != 0 ( nurl_str_eq ( string_data from ) `user` ) {
        : String why ( __mcp_save name @ ?Json { F } )
        ? > ( string_len why ) 0 {
            ( string_push_str m `' stopped, but not taken out of your config: ` )
            ( string_push_str m ( string_data why ) )
            ( __mcp_say ss ( string_data m ) T )
        } {
            ( string_push_str m ? running `' stopped and taken out of ` `' taken out of ` )
            ( string_push_str m ( string_data ( config_user_file ) ) )
            ( __mcp_say ss ( string_data m ) F )
        }
    } {
        ( string_push_str m ? ( nurl_str_eq ( string_data from ) `project` ) `' stopped for this session: this project's own file (.mcp.json, .ncode.json) names it` `' stopped for this session: the file named with --config or --mcp-config names it` )
        ( __mcp_say ss ( string_data m ) F )
    }
    ( __mcp_push ss )
}

@ __mcp_list Session ss → v {
    : Json arr ( mcp_hub_json . ss hub )
    ? == 0 ( json_arr_len arr ) {
        ( nurl_print `no MCP servers; /mcp add NAME COMMAND ARGS… (or NAME URL) adds one to ` )
        ( nurl_print ( string_data ( config_user_file ) ) )
        ( nurl_print `\n` )
        ^
    } {}
    : ~ i k 0
    ~ < k ( json_arr_len arr ) {
        ?? ( json_arr_get arr k ) {
            T o → {
                : b up != 0 ( nurl_str_eq ( string_data ( saved_str o `status` ) ) `running` )
                ( nurl_print `  ` )
                ( nurl_print ( string_data ( saved_str o `name` ) ) )
                ? up {
                    : i nt ?? ( json_obj_get o `tools` ) { T t → ( json_arr_len t ) F → 0 }
                    ( nurl_print `  running, ` )
                    ( nurl_print ( nurl_str_int nt ) )
                    ( nurl_print ? == nt 1 ` tool` ` tools` )
                } {
                    ( ui_err . ss ui )
                    ( nurl_print `  failed: ` )
                    ( nurl_print ( string_data ( saved_str o `error` ) ) )
                    ( ui_reset . ss ui )
                }
                ( ui_dim . ss ui )
                ( nurl_print `  ` )
                ( nurl_print ( string_data ( saved_str o `line` ) ) )
                ( nurl_print `  (` )
                ( nurl_print ( string_data ( saved_str o `source` ) ) )
                ( nurl_print `)` )
                ( ui_reset . ss ui )
                ( nurl_print `\n` )
            }
            F → {}
        }
        = k + k 1
    }
}

// `/mcp …` typed (`web`: sent from a /remote browser as a message).
@ __mcp_cmd inout Session ss String line b web → v {
    : ( Vec String ) w ( __words line )
    : i n ( vec_len [String] w )
    : s op ? > n 1 ( string_data ( vec_at [String] w 1 ) ) `list`
    ? ( nurl_str_eq op `list` ) { ( __mcp_list ss ) ( __mcp_push ss ) ^ } {}
    ? & != 0 ( nurl_str_eq op `remove` ) == n 3 {
        ( __mcp_remove ss ( string_data ( vec_at [String] w 2 ) ) )
        ( session_save ss )
        ^
    } {}
    ? & != 0 ( nurl_str_eq op `add` ) >= n 4 {
        : String what ( vec_at [String] w 3 )
        : String lw ( string_to_lower ( string_clone what ) )
        : Json ent ( json_obj_new )
        ? & == n 4 | ( string_starts_with lw `https://` ) ( string_starts_with lw `http://` ) {
            ( json_obj_set ent `url` ( json_str_lit ( string_data what ) ) )
        } {
            ( json_obj_set ent `command` ( json_str_lit ( string_data what ) ) )
            : Json args ( json_arr_new )
            : ~ i k 4
            ~ < k n {
                ( json_arr_push args ( json_str_lit ( string_data ( vec_at [String] w k ) ) ) )
                = k + k 1
            }
            ( json_obj_set ent `args` args )
        }
        ( __mcp_add ss ( string_data ( vec_at [String] w 2 ) ) ent web )
        ^
    } {}
    ( nurl_print `usage: /mcp [list] | /mcp add NAME COMMAND [ARGS…] | /mcp add NAME URL | /mcp remove NAME\n` )
}

// A /remote browser's MCP dialog: {op: "list" | "add" | "remove", name,
// server} (an "M…" message's JSON).
@ __mcp_remote inout Session ss s text → v {
    ?? ( json_parse text ) {
        T j → {
            : String op ( saved_str j `op` )
            : String name ( saved_str j `name` )
            ? ( nurl_str_eq ( string_data op ) `add` ) {
                : Json ent ?? ( json_obj_get j `server` ) { T e → ( json_clone e ) F → ( json_null ) }
                ( __mcp_add ss ( string_data name ) ent T )
                ^
            } {}
            ? ( nurl_str_eq ( string_data op ) `remove` ) {
                ( __mcp_remove ss ( string_data name ) )
                ( session_save ss )
                ^
            } {}
        }
        F _ → {}
    }
    ( __mcp_push ss )
}

// A line from the user; F at the end of input (or Ctrl-D / Ctrl-C at
// the line editor).
@ read_input ( Vec String ) history → ?String {
    ( flush )
    ^ ( term_read_line `› ` history )
}

// The server /remote uses: remote_url, or the API root without its /v1.
@ __remote_root Config c → String {
    ? > ( string_len . c remote_url ) 0 { ^ ( string_clone . c remote_url ) } {}
    : ~ String b ( string_clone . c base_url )
    ? ( string_ends_with b `/` ) { = b ( string_substr b 0 - ( string_len b ) 1 ) } {}
    ? ( string_ends_with b `/v1` ) { = b ( string_substr b 0 - ( string_len b ) 3 ) } {}
    ^ b
}

// The token /remote sends: remote_key_env's variable, or the API key.
@ __remote_key Session ss → String {
    : ~ String key ( string_new )
    ? > ( string_len . . ss cfg remote_key_env ) 0 { ( _env_set_str key ( string_data . . ss cfg remote_key_env ) ) } { = key ( config_api_key . ss cfg ) }
    ^ key
}

// The call a tool result answers (`id`), found in the replies before
// message `at` (F: none).
@ __call_tc ( Vec Json ) msgs i at String id → ?Json {
    : ~ i k - at 1
    ~ > k 0 {
        : Json m ( vec_at [Json] msgs k )
        ?? ( json_obj_get m `tool_calls` ) {
            T tcs → {
                : ~ i j 0
                ~ < j ( json_arr_len tcs ) {
                    ?? ( json_arr_get tcs j ) {
                        T tc → { ? != 0 ( nurl_str_eq ( openai_call_id tc ) ( string_data id ) ) { ^ @ ?Json { T ( json_clone tc ) } } {} }
                        F → {}
                    }
                    = j + j 1
                }
            }
            F → {}
        }
        = k - k 1
    }
    ^ @ ?Json { F }
}

// … as the transcript shows it.
@ __call_of ( Vec Json ) msgs i at String id → String {
    : ~ i k - at 1
    ~ > k 0 {
        : Json m ( vec_at [Json] msgs k )
        ?? ( json_obj_get m `tool_calls` ) {
            T tcs → {
                : ~ i j 0
                ~ < j ( json_arr_len tcs ) {
                    ?? ( json_arr_get tcs j ) {
                        T tc → {
                            ? != 0 ( nurl_str_eq ( openai_call_id tc ) ( string_data id ) ) {
                                ^ ( __call_line ( openai_call_name tc ) ( openai_call_args tc ) )
                            } {}
                        }
                        F → {}
                    }
                    = j + j 1
                }
            }
            F → {}
        }
        = k - k 1
    }
    ^ ( string_from `a tool` )
}

// The conversation so far into a new /remote session: what a browser
// following it from the start would have seen.
@ __remote_replay Session ss → v {
    ? > ( string_len . ss summary ) 0 { ( remote_note `(the turns before were compressed into a summary)` ) } {}
    : ~ i k 1
    ~ < k ( vec_len [Json] . ss msgs ) {
        : Json m ( vec_at [Json] . ss msgs k )
        : String role ( saved_str m `role` )
        : String content ( img_msg_text m )
        : s r ( string_data role )
        ? != 0 ( nurl_str_eq r `user` ) { ( remote_user ( string_data content ) F `` ) } {}
        ? != 0 ( nurl_str_eq r `assistant` ) {
            : String said ( string_trim content )
            ? > ( string_len said ) 0 { ( remote_reply ( string_data said ) `` ) } {}
        } {}
        ? != 0 ( nurl_str_eq r `tool` ) {
            : String tid ( saved_str m `tool_call_id` )
            : String callln ( __call_of . ss msgs k tid )
            : ~ String cname ( string_new )
            : ~ String cargs ( string_new )
            ?? ( __call_tc . ss msgs k tid ) {
                T tc → { = cname ( string_from ( openai_call_name tc ) ) = cargs ( string_from ( openai_call_args tc ) ) }
                F → {}
            }
            : b err ( string_starts_with content `Error: ` )
            : String out ? err ( string_substr content 7 - ( string_len content ) 7 ) content
            : String cut ? > ( string_len out ) 8000 ( string_substr out 0 8000 ) ( string_clone out )
            ( remote_tool ( string_data callln ) ( string_data cname ) ( string_data cargs ) ( string_data ( __result_line ( string_data out ) ) ) ( string_data cut ) err )
        } {}
        = k + k 1
    }
}

// A taken-up conversation's /remote session, on again: the same one when
// the server still has it (the browser that took it carries on), else a
// new one with the conversation so far replayed into it.
@ __remote_rejoin inout Session ss Json r → v {
    : String url ( saved_str r `url` )
    : String key ( __remote_key ss )
    ?? ( remote_rejoin ( string_data url ) ( string_data key ) ( saved_int r `id` ) ( string_data ( saved_str r `secret` ) ) ( string_data ( saved_str r `link` ) ) ( string_data . . ss cfg model ) ( saved_int r `taken` ) ) {
        T link → {
            = . ss remote_keep ( string_new )
            ( nurl_print `remote: on again, the same session: ` )
            ( nurl_print ( string_data link ) )
            ( nurl_print `\n` )
            : i _w ( __ctx_window ss F )
            ( __push_tokens ss )
            ( __mcp_push ss )
        }
        F why → {
            ( nurl_print `remote: the saved session cannot be taken up (` )
            ( nurl_print ( string_data why ) )
            ( nurl_print `); a new one, with the conversation so far:\n` )
            ( __remote_start ss )
            ? ( remote_on ) { ( __remote_replay ss ) } {
                ( nurl_print `remote: the saved session stays with the conversation; /remote tries again, /remote off lets it go\n` )
            }
        }
    }
    ( session_save ss )
}

// Open a /remote session and say where to take it.
@ __remote_start inout Session ss → v {
    ? ( remote_on ) {
        ( nurl_print `remote: on — open ` )
        ( nurl_print ( string_data ( remote_link ) ) )
        ( nurl_print `\n` )
        ^
    } {}
    : String root ( __remote_root . ss cfg )
    : String key ( __remote_key ss )
    : String client ( string_from `ncode ` )
    ( string_push_str client ( VERSION ) )
    : String cwd ?? ( env_cwd ) { T c → c F _ → ( string_from `.` ) }
    ?? ( remote_start ( string_data root ) ( string_data key ) ( string_data client ) ( string_data cwd ) ( string_data . . ss cfg model ) ) {
        T link → {
            = . ss remote_keep ( string_new )
            ( nurl_print `remote: open this link in your browser to follow this session there and write to it:\n  ` )
            ( nurl_print ( string_data link ) )
            ( nurl_print `\n` )
            // the browser's meter from the start: the conversation so far
            // (estimated before the first reply) and the model's context
            ? == . ss ctx_tokens 0 {
                = . ss ctx_tokens ( __ctx_estimate . ss msgs )
                = . ss ctx_est T
                ( __ctx_counted ss )
            } {}
            : i _w ( __ctx_window ss F )
            ( __push_tokens ss )
            ( __mcp_push ss )
        }
        F e → {
            ( ui_err . ss ui )
            ( nurl_print `remote: ` )
            ( nurl_print ( string_data e ) )
            ( ui_reset . ss ui )
            ( nurl_print `\n` )
        }
    }
}

// The next line to act on: "L…" typed, "W…" from the browser, "E" at the
// end of input. With /remote on, the browser is listened to while waiting.
@ __next_input Session ss ( Vec String ) history → String {
    ? ( remote_keys ) {} {
        ?? ( read_input history ) {
            T l → {
                : String o ( string_from `L` )
                ( string_push_str o ( string_data l ) )
                ^ o
            }
            F → { ^ ( string_from `E` ) }
        }
    }
    // a connection status said just now: the next one takes its line
    // (rin_next has wiped the prompt line below it), where the terminal
    // is edited raw — a Windows console echoes the line being typed
    : ~ b status_above F
    : b in_place & . . ss ui tty ! ( on_windows )
    ~ T {
        : String m ( rin_next `› ` history )
        : i k ? > ( string_len m ) 0 ( string_get m 0 ) 69
        : String rest ( string_substr m 1 - ( string_len m ) 1 )
        ? == k 67 {
            ? & status_above in_place {
                ( nurl_print ( string_data ( ansi_cursor_up 1 ) ) )
                ( nurl_print ( string_data ( ansi_clear_line ) ) )
            } {}
            ( ui_dim . ss ui )
            ( nurl_print `(` )
            ( nurl_print ( string_data rest ) )
            ( nurl_print `)\n` )
            ( ui_reset . ss ui )
            = status_above T
            continue
        } {}
        = status_above F
        ? == k 78 {
            ( ui_dim . ss ui )
            ( nurl_print `(` )
            ( nurl_print ( string_data rest ) )
            ( nurl_print `)\n` )
            ( ui_reset . ss ui )
            continue
        } {}
        ? == k 65 { continue } {}
        ? == k 83 {
            : ( Vec String ) parts ( __rs_split rest )
            // taken: the conversation remembers it, past a restart
            ? > ( vec_len [String] parts ) 3 {
                ?? ( string_to_int ( vec_at [String] parts 3 ) ) { T n → { ( remote_taken n ) } F _ → {} }
            } {}
            ( nurl_print `› ` )
            ( nurl_print ( string_data ( vec_at [String] parts 0 ) ) )
            ( ui_dim . ss ui )
            : String names ( __file_names ( string_data ( vec_at [String] parts 1 ) ) )
            ? > ( string_len names ) 0 {
                ( nurl_print `  [+ ` )
                ( nurl_print ( string_data names ) )
                ( nurl_print `]` )
            } {}
            ( nurl_print `   ← from the browser` )
            ( ui_reset . ss ui )
            ( nurl_print `\n` )
            : String o ( string_from `W` )
            ( string_push_str o ( string_data rest ) )
            ^ o
        } {}
        ^ m
    }
    ^ ( string_from `E` )
}

// A browser message's three parts (text, files, what the model gets of
// them), apart by RS.
@ __rs_split String m → ( Vec String ) {
    : String rs ( string_new )
    ( string_push_char rs 30 )
    : ~ ( Vec String ) p ( string_split m ( string_data rs ) )
    ~ < ( vec_len [String] p ) 3 { ( vec_push [String] p ( string_new ) ) }
    ^ p
}

// The names in a JSON array of file heads, comma-separated.
@ __file_names s files → String {
    : ~ String out ( string_new )
    ? == ( nurl_str_len files ) 0 { ^ out } {}
    ?? ( json_parse files ) {
        T a → {
            : ~ i k 0
            ~ < k ( json_arr_len a ) {
                ?? ( json_arr_get a k ) {
                    T f → {
                        ?? ( json_obj_get f `name` ) {
                            T n → {
                                ? > ( string_len out ) 0 { ( string_push_str out `, ` ) } {}
                                ( string_push_str out ( json_str_data n ) )
                            }
                            F → {}
                        }
                    }
                    F → {}
                }
                = k + k 1
            }
        }
        F _ → {}
    }
    ^ out
}

@ repl inout Session ss → v {
    : ( Vec String ) history ( vec_new [String] )
    ~ T {
        : String got ( __next_input ss history )
        ? | == ( string_len got ) 0 == ( string_get got 0 ) 69 { ( nurl_print `\n` ) ^ } {}
        // a /remote browser's MCP dialog
        ? == ( string_get got 0 ) 77 {
            ( __mcp_remote ss ( string_data ( string_substr got 1 - ( string_len got ) 1 ) ) )
            continue
        } {}
        : b web == ( string_get got 0 ) 87
        : ( Vec String ) parts ( __rs_split ( string_substr got 1 - ( string_len got ) 1 ) )
        : String line ( string_trim ( vec_at [String] parts 0 ) )
        : String files ( string_clone ( vec_at [String] parts 1 ) )
        : String attached ( string_clone ( vec_at [String] parts 2 ) )
        ? & & == ( string_len line ) 0 == ( string_len attached ) 0 == ( string_len files ) 0 { continue } {}
        ( vec_push [String] history ( string_clone line ) )
        : s l ( string_data line )
        ? | != 0 ( nurl_str_eq l `/exit` ) != 0 ( nurl_str_eq l `/quit` ) { ^ } {}
        ? != 0 ( nurl_str_eq l `/help` ) { ( __help ) continue } {}
        ? != 0 ( nurl_str_eq l `/remote` ) { ( __remote_start ss ) ( session_save ss ) continue } {}
        ? != 0 ( nurl_str_eq l `/remote off` ) {
            ? | ( remote_on ) ( remote_close_due ) {
                : String why ( remote_stop )
                ? == ( string_len why ) 0 { ( nurl_print `remote: closed\n` ) } {
                    ( nurl_print `remote: closed here, but the server was not told (` )
                    ( nurl_print ( string_data why ) )
                    ( nurl_print `) — it shows the session as away; /remote off tries again\n` )
                }
            } { ( nurl_print `remote: off\n` ) }
            = . ss remote_keep ( string_new )
            ( session_save ss )
            continue
        } {}
        ? != 0 ( nurl_str_eq l `/clear` ) {
            ( remote_note `(new conversation)` )
            ( session_reset ss )
            = . ss ctx_tokens 0
            = . ss ctx_msgs 0
            ( __push_tokens ss )
            ( nurl_print `(new conversation)\n` )
            continue
        } {}
        ? | != 0 ( nurl_str_eq l `/thinking` ) != 0 ( nurl_str_starts l `/thinking ` ) {
            : String arg ( string_trim ( string_substr line 9 - ( string_len line ) 9 ) )
            : s a ( string_data arg )
            ? | != 0 ( nurl_str_eq a `enable` ) | != 0 ( nurl_str_eq a `on` ) != 0 ( nurl_str_eq a `show` ) {
                = . . ss cfg show_thinking T
            } {
                ? | != 0 ( nurl_str_eq a `disable` ) | != 0 ( nurl_str_eq a `off` ) != 0 ( nurl_str_eq a `hide` ) {
                    = . . ss cfg show_thinking F
                } {
                    ? > ( string_len arg ) 0 {
                        ( nurl_print `usage: /thinking [enable|disable]\n` )
                        continue
                    } {}
                }
            }
            ( nurl_print ? . . ss cfg show_thinking `thinking: shown\n` `thinking: hidden\n` )
            continue
        } {}
        ? != 0 ( nurl_str_eq l `/tools` ) { ( __list_tools ss ) continue } {}
        ? | != 0 ( nurl_str_eq l `/mcp` ) != 0 ( nurl_str_starts l `/mcp ` ) { ( __mcp_cmd ss line web ) continue } {}
        ? | != 0 ( nurl_str_eq l `/image` ) != 0 ( nurl_str_starts l `/image ` ) {
            : String ip ( string_trim ( string_substr line 6 - ( string_len line ) 6 ) )
            ? > ( string_len ip ) 0 { : b _a ( __img_attach ss ( string_data ip ) ) } {
                ? == 0 ( vec_len [Img] . ss pend ) { ( nurl_print `no images attached; /image PATH attaches one to your next message\n` ) } {
                    : ~ i k 0
                    ~ < k ( vec_len [Img] . ss pend ) {
                        ( nurl_print `  ` )
                        ( nurl_print ( string_data . ( vec_at [Img] . ss pend k ) name ) )
                        ( nurl_print `\n` )
                        = k + k 1
                    }
                }
            }
            continue
        } {}
        ? != 0 ( nurl_str_eq l `/tokens` ) {
            : i win ( __ctx_window ss F )
            : i cur ( __ctx_now ss 0 )
            ( nurl_print `context ` )
            ( nurl_print ? ( __ctx_now_est ss ) `~` `` )
            ( nurl_print ( nurl_str_int cur ) )
            ? > win 0 {
                ( nurl_print ` of ` )
                ( nurl_print ( nurl_str_int win ) )
                ( nurl_print ` (` )
                ( nurl_print ( nurl_str_int / * cur 100 win ) )
                ( nurl_print ` %` )
                ? > . . ss cfg auto_compress 0 {
                    ( nurl_print `; compressed at ` )
                    ( nurl_print ( nurl_str_int . . ss cfg auto_compress ) )
                    ( nurl_print ` %` )
                } {}
                ( nurl_print `)` )
            } { ( nurl_print ` (the model's context is not known: set context_window)` ) }
            ( nurl_print `\nused: prompt ` )
            ( nurl_print ( nurl_str_int . ss prompt_tokens ) )
            ( nurl_print `, completion ` )
            ( nurl_print ( nurl_str_int . ss completion_tokens ) )
            ? > . ss compressed 0 {
                ( nurl_print `; compressed ` )
                ( nurl_print ( nurl_str_int . ss compressed ) )
                ( nurl_print ` time(s)` )
            } {}
            ( nurl_print `\n` )
            continue
        } {}
        ? | != 0 ( nurl_str_eq l `/compress` ) != 0 ( nurl_str_starts l `/compress ` ) {
            : String focus ( string_trim ( string_substr line 9 - ( string_len line ) 9 ) )
            ( remote_busy T )
            ( remote_stop_clear )
            : i _t ( remote_turn_next )
            : b _c ( compress ss ( string_data focus ) `/compress` )
            // (stopped from the browser while it ran: said, and done with)
            ? ( remote_stop_asked ) { ( __stopped ss ) } {}
            ( session_save ss )
            ( remote_busy F )
            continue
        } {}
        ? != 0 ( nurl_str_eq l `/models` ) {
            ?? ( openai_models . ss api ) {
                T ids → {
                    : ~ i k 0
                    ~ < k ( vec_len [String] ids ) {
                        ( nurl_print `  ` )
                        ( nurl_print ( string_data ( vec_at [String] ids k ) ) )
                        ( nurl_print `\n` )
                        = k + k 1
                    }
                }
                F e → { ( nurl_print ( string_data ( openai_err_text e ) ) ) ( nurl_print `\n` ) }
            }
            continue
        } {}
        ? != 0 ( nurl_str_starts l `/model` ) {
            : String rest ( string_trim ( string_substr line 6 - ( string_len line ) 6 ) )
            ? > ( string_len rest ) 0 {
                ( remote_model ( string_data rest ) )
                = . . ss cfg model rest
                // (another model, another context — and whether it takes
                // images is not known yet: a refusal then takes them out)
                = . ss n_ctx 0
                = . ss win_tries 0
                = . ss vision 0
            } {}
            ( nurl_print `model: ` )
            ( nurl_print ( string_data . . ss cfg model ) )
            ( nurl_print `\n` )
            continue
        } {}
        ? != 0 ( nurl_str_starts l `/` ) {
            ( nurl_print `unknown command; /help lists them\n` )
            continue
        } {}
        : String heads ? web ( string_clone files ) ( __img_heads . ss pend )
        ( remote_user l web ( string_data heads ) )
        : ~ String said ( string_clone line )
        ? > ( string_len attached ) 0 {
            ? > ( string_len said ) 0 { ( string_push_str said `\n\n` ) } {}
            ( string_push_str said ( string_data attached ) )
        } {}
        ? web { ( __img_remote ss ( string_data files ) said ) } {}
        ( ask ss ( string_data said ) )
        ( nurl_print `\n` )
    }
}

// ── main ────────────────────────────────────────────────────────────

@ main → i {
    : ArgParser p ( args_new `ncode` `a coding agent for the terminal, on any OpenAI-compatible chat API` )
    ( args_opt p `prompt` 112 `TEXT` `run this one task, then exit` )
    ( args_opt p `base-url` 0 `URL` `the API root, e.g. https://api.openai.com/v1 (NCODE_BASE_URL)` )
    ( args_opt p `model` 109 `NAME` `the model (NCODE_MODEL)` )
    ( args_opt p `api-key-env` 0 `VAR` `the environment variable that holds the API key (NCODE_API_KEY_ENV; default NCODE_API_KEY, then OPENAI_API_KEY)` )
    ( args_opt p `config` 0 `FILE` `a config file to read after the usual ones` )
    ( args_opt p `mcp-config` 0 `FILE` `read MCP servers from this file (as .mcp.json)` )
    ( args_flag p `no-mcp` 0 `start no MCP servers` )
    ( args_opt p `max-turns` 0 `N` `model round trips for one request (default 50)` )
    ( args_opt p `max-tokens` 0 `N` `most tokens in one reply` )
    ( args_opt p `temperature` 0 `X` `sampling temperature` )
    ( args_flag p `yes` 121 `let tools write files and run commands without asking` )
    ( args_flag p `dangerously-skip-permissions` 0 `ask for nothing: tools write and run without asking, and the project's MCP servers start unapproved` )
    ( args_flag p `show-thinking` 0 `print the model's reasoning as it streams` )
    ( args_opt p `image` 105 `FILE` `attach a PNG or JPEG to the first message (again for more)` )
    ( args_flag p `remote` 0 `start with /remote on: the session can be followed and driven from a browser` )
    ( args_opt p `remote-url` 0 `URL` `the nurllama server /remote uses (NCODE_REMOTE_URL; default: the API root without /v1)` )
    ( args_flag p `continue` 99 `take up this directory's latest conversation again` )
    ( args_opt p `resume` 0 `ID` `take up the saved conversation ID again (--sessions lists them)` )
    ( args_flag p `sessions` 0 `list this directory's saved conversations, then exit` )
    ( args_flag p `no-save` 0 `keep this conversation only in memory (config: "save_sessions": false)` )
    ( args_flag p `list-models` 0 `print the models the server offers, then exit` )
    ( args_flag p `wizard` 0 `set ncode up question by question (server, key variable, model, …) and save the answers` )
    ( args_flag p `version` 0 `print the version` )
    ( args_flag p `help` 104 `this help` )
    ? ( args_parse_argv p ) {} {
        ( nurl_eprint `ncode: ` )
        ( nurl_eprint ( args_error p ) )
        ( nurl_eprint `\n` )
        ^ 2
    }
    ? ( args_present p `help` ) { ( nurl_print ( string_data ( args_usage p ) ) ) ^ 0 } {}
    ? ( args_present p `version` ) { ( nurl_print `ncode ` ) ( nurl_print ( VERSION ) ) ( nurl_print `\n` ) ^ 0 } {}
    ? ( args_present p `sessions` ) { ^ ( __list_saved ) } {}

    // configuration: built-in defaults, the user's file, the project's
    // file and .mcp.json, NCODE_* variables, then the flags
    : ~ Config cfg ( config_default )
    : String ufile ( config_user_file )
    ? > ( string_len ufile ) 0 { ( config_load_file cfg ( string_data ufile ) F `user` ) } {}
    ( config_load_file cfg `.ncode.json` F `project` )
    ( config_load_file cfg `.mcp.json` T `project` )
    // the files the user names are theirs
    ?? ( args_value p `config` ) { T f → { ( config_load_file cfg ( string_data f ) F `flag` ) } F → {} }
    ?? ( args_value p `mcp-config` ) { T f → { ( config_load_file cfg ( string_data f ) T `flag` ) } F → {} }
    ( _env_set_str . cfg base_url `NCODE_BASE_URL` )
    ( _env_set_str . cfg model `NCODE_MODEL` )
    ( _env_set_str . cfg key_env `NCODE_API_KEY_ENV` )
    ( _env_set_str . cfg remote_url `NCODE_REMOTE_URL` )
    ?? ( args_value p `base-url` ) { T v → { = . cfg base_url v } F → {} }
    ?? ( args_value p `model` ) { T v → { = . cfg model v } F → {} }
    ?? ( args_value p `api-key-env` ) { T v → { = . cfg key_env v } F → {} }
    ?? ( args_value p `remote-url` ) { T v → { = . cfg remote_url v } F → {} }
    ?? ( args_value p `max-turns` ) { T v → { ?? ( string_to_int v ) { T n → { = . cfg max_turns n } F _ → {} } } F → {} }
    ?? ( args_value p `max-tokens` ) { T v → { ?? ( string_to_int v ) { T n → { = . cfg max_tokens n } F _ → {} } } F → {} }
    ?? ( args_value p `temperature` ) { T v → { ?? ( string_to_float v ) { T x → { = . cfg temperature x } F _ → {} } } F → {} }
    ? ( args_present p `show-thinking` ) { = . cfg show_thinking T } {}
    ? ( args_present p `no-mcp` ) { = . cfg mcp_servers ( json_obj_new ) } {}
    ? ( args_present p `no-save` ) { = . cfg save_sessions F } {}

    // the system prompt, as a file of the user's to tune
    : String made ( prompt_file_ensure )
    ? > ( string_len made ) 0 {
        ( nurl_eprint `ncode: the system prompt is in ` )
        ( nurl_eprint ( string_data made ) )
        ( nurl_eprint ` — edit it to tune ncode (delete it for the built-in again)\n` )
    } {}

    // the wizard: when asked for, or on a terminal while no model is set
    : b tty & ( term_is_tty 0 ) ( term_is_tty 1 )
    : ~ b wiz ( args_present p `wizard` )
    ? & & ! wiz tty & == ( string_len . cfg model ) 0 ! ( args_present p `list-models` ) {
        ( nurl_print `No model is set up yet.\n` )
        = wiz T
    } {}
    ? wiz {
        ? ( term_is_tty 0 ) {} {
            ( nurl_eprint `ncode: --wizard asks its questions on a terminal: run it in one\n` )
            ^ 2
        }
        ? ( wizard_run cfg ( string_data ufile ) ) {} {
            ( nurl_print `\nSetup left; nothing saved.\n` )
            ^ 1
        }
    } {}

    // the key: the named variable, else the usual ones
    : String key ( config_api_key cfg )
    ? & > ( string_len . cfg key_env ) 0 == ( string_len key ) 0 {
        ( nurl_eprint `ncode: the API key variable ` )
        ( nurl_eprint ( string_data . cfg key_env ) )
        ( nurl_eprint ` is not set\n` )
        ^ 2
    } {}
    : OpenAI api ( openai_new ( string_data . cfg base_url ) ( string_data key ) )

    ? ( args_present p `list-models` ) {
        ?? ( openai_models api ) {
            T ids → {
                : ~ i k 0
                ~ < k ( vec_len [String] ids ) {
                    ( nurl_print ( string_data ( vec_at [String] ids k ) ) )
                    ( nurl_print `\n` )
                    = k + k 1
                }
                ^ 0
            }
            F e → {
                ( nurl_eprint `ncode: ` )
                ( nurl_eprint ( string_data ( openai_err_text e ) ) )
                ( nurl_eprint `\n` )
                ^ 1
            }
        }
    } {}
    ? == ( string_len . cfg model ) 0 {
        ( nurl_eprint `ncode: no model: run ncode --wizard, or give --model (or NCODE_MODEL, or "model" in a config file); --list-models shows what the server has\n` )
        ^ 2
    } {}

    // a saved conversation taken up again: the latest of this directory,
    // or the one named — read before stdin is, or a server started
    : ~ String rid ( string_new )
    ? ( args_present p `continue` ) {
        : String here ?? ( env_cwd ) { T c → c F _ → ( string_from `.` ) }
        : ( Vec Json ) l ( saved_list ( string_data here ) )
        ? == ( vec_len [Json] l ) 0 {
            ( nurl_eprint `ncode: no saved conversation in this directory to continue (--sessions lists them)\n` )
            ^ 2
        } {}
        = rid ( saved_str ( vec_at [Json] l 0 ) `id` )
    } {}
    : ~ b want F
    ? ( args_present p `continue` ) { = want T } {}
    ?? ( args_value p `resume` ) { T v → { = rid v = want T } F → {} }
    : ~ ? Json rgot @ ?Json { F }
    ? want {
        ?? ( __saved_open ( string_data rid ) ) { T g → { = rgot @ ?Json { T g } } F → { ^ 2 } }
    } {}

    // the request: -p, the words after the flags, or stdin when it is not
    // a terminal
    : ~ String task ( string_new )
    ?? ( args_value p `prompt` ) { T v → { = task v } F → {} }
    : ( Vec String ) pos ( args_positionals p )
    : ~ i k 0
    ~ < k ( vec_len [String] pos ) {
        ? > ( string_len task ) 0 { ( string_push_str task ` ` ) } {}
        ( string_push_str task ( string_data ( vec_at [String] pos k ) ) )
        = k + k 1
    }
    // stdin that is not a terminal is the task, or what the task is
    // about: `git diff | ncode -p "review this change"`
    : b stdin_tty ( term_is_tty 0 )
    ? stdin_tty {} {
        ?? ( read_stdin ) {
            T t → {
                : String piped ( string_trim t )
                ? > ( string_len piped ) 0 {
                    ? > ( string_len task ) 0 { ( string_push_str task `\n\n` ) } {}
                    ( string_push_str task ( string_data piped ) )
                } {}
            }
            F _ → {}
        }
    } {}
    : b one_shot > ( string_len task ) 0

    // a tool can ask the user when stdin is the terminal
    : b skip_perms ( args_present p `dangerously-skip-permissions` )
    : ToolCtx ctx @ ToolCtx { | | skip_perms ( args_present p `yes` ) . cfg auto_yes stdin_tty . cfg cmd_timeout_ms }
    ? skip_perms {
        ( nurl_eprint `ncode: --dangerously-skip-permissions: nothing is asked — every write, command and MCP server of this project goes ahead\n` )
    } { ( trust_project_servers cfg ( string_data ufile ) & stdin_tty ( term_is_tty 1 ) ) }
    : McpHub hub ( mcp_hub_start . cfg mcp_servers . cfg mcp_source ( VERSION ) )
    : ~ ( Vec Json ) tools ( builtin_tool_defs )
    ( mcp_hub_tool_defs hub tools )
    : Ui ui ( ui_new )
    : ~ Session ss @ Session { cfg api ctx hub tools ( vec_new [Json] ) ui 0 0 0 0 0 0 F T 0 ( string_new ) ( string_new ) ( string_new ) 0 F ( string_new ) ( vec_new [Img] ) ( vec_new [Img] ) 0 ( string_new ) ( __again_flags p ) ( string_new ) F }
    ( session_reset ss )
    : ~ ? Json rremote @ ?Json { F }
    : ~ b resumed F
    ?? rgot {
        T g → {
            : Json meta ( session_resume ss ( string_data rid ) g )
            = resumed T
            ?? ( json_obj_get meta `remote` ) {
                T r → {
                    // kept (saved again with each turn) until a session is
                    // on, or /remote off: a one-shot turn keeps it too
                    = . ss remote_keep ( json_stringify r )
                    = rremote @ ?Json { T ( json_clone r ) }
                }
                F → {}
            }
        }
        F → {}
    }

    // --image: with the first message
    : ( Vec String ) imgs ( args_values p `image` )
    = k 0
    ~ < k ( vec_len [String] imgs ) {
        ? ( __img_attach ss ( string_data ( vec_at [String] imgs k ) ) ) {} { ^ 2 }
        = k + k 1
    }
    ( __sig_watch )
    ? one_shot {
        : b done ( ask ss ( string_data task ) )
        ( __say_again ss )
        ^ ? done 0 1
    } {}
    ( ui_dim ui )
    ( nurl_print `ncode ` )
    ( nurl_print ( VERSION ) )
    ( nurl_print ` · ` )
    ( nurl_print ( string_data . . ss cfg model ) )
    ( nurl_print ` · ` )
    ( nurl_print ( string_data . . ss cfg base_url ) )
    ? > ( vec_len [McpServer] . . ss hub servers ) 0 {
        ( nurl_print ` · MCP: ` )
        ( nurl_print ( string_data ( mcp_hub_summary . ss hub ) ) )
    } {}
    ( nurl_print `\n/help for commands, Ctrl-D to leave\n` )
    ( ui_reset ui )
    ? resumed { ( __show_resumed ss ) } {}
    ?? rremote { T r → { ( __remote_rejoin ss r ) } F → {} }
    ? & ( args_present p `remote` ) ! ( remote_on ) { ( __remote_start ss ) ( session_save ss ) } {}
    ( repl ss )
    ( session_save ss )
    : String _rs ( remote_stop )
    ( __say_again ss )
    ^ 0
}
