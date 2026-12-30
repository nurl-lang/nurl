// tools/nurl-lsp/main.nu — NURL Language Server.
//
// Stdio JSON-RPC server. Phases shipped so far:
//   1. Protocol lifecycle (initialize / initialized / shutdown / exit).
//   2. Document tracking + compile-driven diagnostics.
//      * textDocument/didOpen / didChange / didClose
//      * On every store-or-update, pipe the buffer to nurlc --stdin
//        with its original path, parse stderr GCC-style lines
//        (`file:line:col: msg` and `... warning: msg`), and emit a
//        `textDocument/publishDiagnostics` notification per URI.
//   3. textDocument/definition (go-to-def).
//      * Lightweight per-line decl scanner indexes top-level @-fns,
//        struct/enum types + variants, and global `:` consts.
//      * Transitively walks `$`-imports starting from each didOpen
//        file so cross-file jumps land in the right place.
//   4. textDocument/rename.
//      * References sweep + declaration site, mapped to a
//        WorkspaceEdit; invalid targets / names → -32602.

$ `stdlib/core/string.nu`
$ `stdlib/core/symtab.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/process.nu`
$ `stdlib/std/path.nu`
$ `stdlib/std/url.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/ext/json.nu`
$ `tools/nurl-lsp/jsonrpc.nu`
$ `stdlib/core/slice.nu`

: ~ b g_shutdown_received F
: ~ b g_exit_requested F

// nurl_sym table doubling as a URI → text store. Key = LSP document
// URI (e.g. `file:///path/to/x.nu`); value = raw file content. nurl_sym
// copies both, so the inputs stay the caller's.
: ~ i g_docs 0

// Newline-separated list of every document URI opened this session.
// g_docs is a sym map (not enumerable), so this parallel roster lets
// textDocument/references sweep all open buffers. Append-once (deduped
// in __track_doc_uri); didClose entries linger harmlessly — the sweep
// reads g_docs[uri] and skips a missing/empty body.
: ~ i g_doc_uris 0

// name → "uri\tline\tkind" decl index, populated by the per-line
// scanner. `kind` is the LSP SymbolKind integer: 12=Function,
// 23=Struct, 10=Enum, 22=EnumMember, 14=Constant. Same-name
// collisions across files survive only as the last write — good
// enough for the MVP; namespacing improves this in a later iteration.
: ~ i g_defs 0

// uri → TSV of (name, line, kind) triplets — one entry per decl
// found in that URI, in source order. Used by textDocument/
// documentSymbol so the editor outline view is a single sym_get
// + parse instead of scanning the file again.
: ~ i g_defs_by_uri 0

// Dual-purpose name-set + TSV iterator. Keys:
//   name → "1"   — membership marker for O(1) dedup
//   :n   → how many there are, :0, :1, … → each, in the order they were
//          first seen — drives completion enumeration (__all_names)
// Two roles in one handle so iteration and existence both fit in
// the same sym table without inventing a second one.
: ~ i g_all_names 0

// Set of absolute filesystem paths already indexed in this session,
// for dedup during transitive `$`-import walks. Value is "1" for any
// member key.
: ~ i g_indexed 0

// Workspace root absolute path (no trailing slash). Captured from
// initialize.params.rootUri / .rootPath. Used to resolve relative
// `$`-import paths to absolute files.
: ~ i g_workspace_root_set 0

// Per-session tool configuration and compiler capability result.
: ~ i g_tools 0

// The server's string tables. Each is the standard library's raw symbol
// table, held in an `i` global for the life of the process; the accessors
// below are the only code that hands one to `nurl_sym_*`, so no caller can
// pass a number that is not a live table. The server is one thread.
: | LspTable { LtTools LtDocs LtDocUris LtDefs LtDefsByUri LtAllNames LtIndexed }

// SAFETY: it only makes the tables, once, before the server reads anything.
unsafe @ __lsp_tables_init → v {
    = g_tools ( nurl_sym_new )
    = g_docs ( nurl_sym_new )
    = g_doc_uris ( nurl_sym_new )
    = g_defs ( nurl_sym_new )
    = g_defs_by_uri ( nurl_sym_new )
    = g_all_names ( nurl_sym_new )
    = g_indexed ( nurl_sym_new )
}

@ __lsp_table LspTable t → i {
    ^ ?? t {
        LtTools → g_tools
        LtDocs → g_docs
        LtDocUris → g_doc_uris
        LtDefs → g_defs
        LtDefsByUri → g_defs_by_uri
        LtAllNames → g_all_names
        LtIndexed → g_indexed
    }
}

// The value bound to `key` in table `t` (an owned copy; `` when absent).
// SAFETY: a table's number comes from nurl_sym_new in __lsp_tables_init, which
// main calls first, and no other code can name one: LspTable has no raw number.
unsafe @ lsp_get LspTable t s key → s { ^ ( nurl_sym_get ( __lsp_table t ) key ) }

// Bind `key` to a copy of `val` in table `t`.
// SAFETY: as lsp_get.
unsafe @ lsp_def LspTable t s key s val → v { ( nurl_sym_def ( __lsp_table t ) key val ) }

@ __build_capabilities → Json {
    : Json caps ( json_obj_new )
    // Full document sync: every didChange carries the whole buffer.
    ( json_obj_set caps `textDocumentSync` ( json_int 1 ) )
    ( json_obj_set caps `definitionProvider` ( json_bool T ) )
    ( json_obj_set caps `referencesProvider` ( json_bool T ) )
    ( json_obj_set caps `renameProvider` ( json_bool T ) )
    ( json_obj_set caps `documentSymbolProvider` ( json_bool T ) )
    ( json_obj_set caps `hoverProvider` ( json_bool T ) )
    // Completion: no trigger characters — VS Code invokes completion
    // on every keystroke by default. resolveProvider:false because we
    // pack everything (label, kind, detail) into the initial response.
    : Json comp ( json_obj_new )
    ( json_obj_set comp `resolveProvider` ( json_bool F ) )
    ( json_obj_set comp `triggerCharacters` ( json_arr_new ) )
    ( json_obj_set caps `completionProvider` comp )
    ( json_obj_set caps `documentFormattingProvider` ( json_bool T ) )
    ( json_obj_set caps `workspaceSymbolProvider` ( json_bool T ) )
    ( json_obj_set caps `foldingRangeProvider` ( json_bool T ) )
    ^ caps
}

@ __build_server_info → Json {
    : Json info ( json_obj_new )
    ( json_obj_set info `name` ( json_str_lit `nurl-lsp` ) )
    ( json_obj_set info `version` ( json_str_lit `0.7.0` ) )
    ^ info
}

@ __make_response Json id Json result → Json {
    : Json env ( json_obj_new )
    ( json_obj_set env `jsonrpc` ( json_str_lit `2.0` ) )
    ( json_obj_set env `id` id )
    ( json_obj_set env `result` result )
    ^ env
}

@ __make_error Json id i code s msg → Json {
    : Json err ( json_obj_new )
    ( json_obj_set err `code` ( json_int code ) )
    ( json_obj_set err `message` ( json_str_lit msg ) )
    : Json env ( json_obj_new )
    ( json_obj_set env `jsonrpc` ( json_str_lit `2.0` ) )
    ( json_obj_set env `id` id )
    ( json_obj_set env `error` err )
    ^ env
}

@ __make_notification s method Json params → Json {
    : Json env ( json_obj_new )
    ( json_obj_set env `jsonrpc` ( json_str_lit `2.0` ) )
    ( json_obj_set env `method` ( json_str_lit method ) )
    ( json_obj_set env `params` params )
    ^ env
}

// ── Diagnostic builders ─────────────────────────────────────────────
//
// LSP DiagnosticSeverity: 1=Error, 2=Warning, 3=Info, 4=Hint.
// We map the compiler's `warning:` prefix to Warning, everything else
// to Error.

@ __build_position i line i col → Json {
    : Json p ( json_obj_new )
    ( json_obj_set p `line` ( json_int line ) )
    ( json_obj_set p `character` ( json_int col ) )
    ^ p
}

@ __build_diagnostic i line i col i severity s msg → Json {
    // Single-character range — LSP requires both endpoints. The
    // compiler's caret points at one column; we emit a one-character
    // range so editors draw a single-glyph squiggle. Conversion:
    // compiler uses 1-based line/col, LSP uses 0-based.
    : i l0 - line 1
    : i c0 - col 1
    : Json d ( json_obj_new )
    : Json range ( json_obj_new )
    ( json_obj_set range `start` ( __build_position l0 c0 ) )
    ( json_obj_set range `end` ( __build_position l0 + c0 1 ) )
    ( json_obj_set d `range` range )
    ( json_obj_set d `severity` ( json_int severity ) )
    ( json_obj_set d `source` ( json_str_lit `nurl` ) )
    ( json_obj_set d `message` ( json_str_lit msg ) )
    ^ d
}

// LSP positions count UTF-16 code units; the source and compiler offsets are
// UTF-8 bytes. This also represents EOF on a final line without a newline.
@ __position_at_byte s text i at → Json {
    : i n ( nurl_str_len text )
    : ( Slice u ) p ( slice_of_str text )
    : ~ i k 0
    : ~ i line 0
    : ~ i col 0
    ~ & < k n < k at {
        : i c ( slice_byte p k )
        ? == c 10 { = line + line 1 = col 0 } {
            ? | < c 128 >= c 192 { = col + col ? >= c 240 2 1 } {}
        }
        = k + k 1
    }
    ^ ( __build_position line col )
}

// A source byte column is clamped at the end of its line, then converted
// to UTF-16. A diagnostic with no column underlines the whole line.
@ __diagnostic_range s content i ln i cn → Json {
    : ( Slice u ) content_v ( slice_of_str content )
    : i n ( nurl_str_len content )
    : ~ i start 0
    : ~ i row 1
    ~ & < start n < row ln {
        ? == ( slice_byte content_v start ) 10 { = row + row 1 } {}
        = start + start 1
    }
    : ~ i end start
    ~ & < end n & != ( slice_byte content_v end ) 10 != ( slice_byte content_v end ) 13 { = end + end 1 }
    ? > cn 0 {
        = start + start - cn 1
        ? > start end { = start end } {}
        : ~ i next + start 1
        // Include an entire UTF-8 character, never half a surrogate pair.
        ~ & < next end & >= ( slice_byte content_v next ) 128 < ( slice_byte content_v next ) 192 { = next + next 1 }
        ? < next end { = end next } {}
    } {}
    : Json range ( json_obj_new )
    ( json_obj_set range `start` ( __position_at_byte content start ) )
    ( json_obj_set range `end` ( __position_at_byte content end ) )
    ^ range
}

// Recognise path:line[:column]: error/warning prefixes. A drive-letter or
// another colon inside a filename is not a diagnostic separator. Requiring
// the severity prefix also excludes the compiler's source/caret decoration.
@ __parse_diag_line s line s source_path s content → ?Json {
    : ( Slice u ) line_v ( slice_of_str line )
    : i n ( nurl_str_len line )
    : ~ i k 0
    ~ < k n {
        ? != ( slice_byte line_v k ) 58 { = k + k 1 continue } {}
        : i path_end k
        = k + k 1
        : i digits k
        : ~ i ln 0
        ~ & < k n & >= ( slice_byte line_v k ) 48 <= ( slice_byte line_v k ) 57 {
            ? > ln 100000000 { ^ @ ?Json { F } } {}
            = ln + * ln 10 - ( slice_byte line_v k ) 48
            = k + k 1
        }
        ? | == k digits | <= ln 0 | >= k n != ( slice_byte line_v k ) 58 { continue } {}
        = k + k 1
        : ~ i cn 0
        : i cols k
        ~ & < k n & >= ( slice_byte line_v k ) 48 <= ( slice_byte line_v k ) 57 {
            ? > cn 100000000 { ^ @ ?Json { F } } {}
            = cn + * cn 10 - ( slice_byte line_v k ) 48
            = k + k 1
        }
        ? > k cols {
            ? | <= cn 0 | >= k n != ( slice_byte line_v k ) 58 { continue } {}
            = k + k 1
        } {}
        ~ & < k n | == ( slice_byte line_v k ) 32 == ( slice_byte line_v k ) 9 { = k + k 1 }
        : String msg ( __substr line k n )
        : b warning ( __string_starts_with msg `warning: ` )
        ? ! | warning ( __string_starts_with msg `error: ` ) { continue } {}
        : String path ( __substr line 0 path_end )
        : b same != 0 ( nurl_str_eq ( string_data path ) source_path )
        : Json d ( __build_diagnostic 1 1 ? warning 2 1 ( string_data msg ) )
        ? same {
            ( json_obj_set d `range` ( __diagnostic_range content ln cn ) )
        } {
            // Imported-file errors belong to that file. Anchor the root
            // notification at its start and retain the real related location.
            ( json_obj_set d `message` ( json_str_lit line ) )
            ( json_obj_set d `range` ( __diagnostic_range content 1 1 ) )
            : s imported ( __read_if_exists ( string_data path ) )
            : Path raw ( path_new ( string_data path ) )
            : ?Path canonical ( path_canonical raw )
            ?? canonical {
                T real → {
                    : String uri ( __path_to_uri ( path_str real ) )
                    : Json location ( json_obj_new )
                    ( json_obj_set location `uri` ( json_str_lit ( string_data uri ) ) )
                    ( json_obj_set location `range` ( __diagnostic_range imported ln cn ) )
                    : Json related ( json_obj_new )
                    ( json_obj_set related `location` location )
                    ( json_obj_set related `message` ( json_str_lit ( string_data msg ) ) )
                    : Json list ( json_arr_new )
                    ( json_arr_push list related )
                    ( json_obj_set d `relatedInformation` list )
                }
                F → {}
            }
        }
        ^ @ ?Json { T d }
    }
    ^ @ ?Json { F }
}

// ── URI ↔ path conversion ────────────────────────────────────────
//
// LSP uses `file:///abs/path`. We strip the `file://` prefix to get
// an absolute filesystem path and prepend it back to build a URI.
// Non-file URIs (untitled:, etc.) round-trip as-is and won't index.

@ __uri_to_path s uri → String {
    : i n ( nurl_str_len uri )
    ? & >= n 7
    & == ( nurl_str_get uri 0 ) 102
    & == ( nurl_str_get uri 1 ) 105
    & == ( nurl_str_get uri 2 ) 108
    & == ( nurl_str_get uri 3 ) 101
    & == ( nurl_str_get uri 4 ) 58
    & == ( nurl_str_get uri 5 ) 47
    == ( nurl_str_get uri 6 ) 47
    {
        // Three slashes total: `file:///`. Skip the first two only,
        // keeping the third as the absolute-path leading slash.
        : ~ i start 7
        ? != 0 ( nurl_str_starts uri `file://localhost/` ) { = start 16 } {}
        ? & >= n + start 3 & == ( nurl_str_get uri start ) 47 == ( nurl_str_get uri + start 2 ) 58 {
            = start + start 1  // file:///C:/... → C:/...
        } {}
        : String raw ( string_new )
        ? & == start 7 & < start n != ( nurl_str_get uri start ) 47 {
            ( string_push_str raw `//` )  // file://server/share → //server/share
        } {}
        : String suffix ( __substr uri start n )
        ( string_push_str raw ( string_data suffix ) )
        : String decoded ( url_percent_decode ( string_data raw ) )
        ^ decoded
    } {}
    ^ ( string_from uri )
}

@ __path_to_uri s path → String {
    : String out ( string_with_cap + 7 ( nurl_str_len path ) )
    ( string_push_str out `file://` )
    // Forward slashes form URI paths on every host. A Windows drive gets
    // the extra leading slash; UNC paths retain their authority.
    : ~ String normalized ( string_from path )
    ? | & >= ( string_len normalized ) 2 == ( string_get normalized 1 ) 58 != 0 ( nurl_str_starts path `\\\\` ) {
        = normalized ( string_replace normalized `\\` `/` )
    } {}
    : String encoded ( url_path_encode ( string_data normalized ) )
    ? & >= ( string_len normalized ) 2 == ( string_get normalized 1 ) 58 {
        ( string_push_char out 47 )
    } {}
    ? != 0 ( nurl_str_starts ( string_data encoded ) `//` ) {
        : String authority_path ( __substr ( string_data encoded ) 2 ( string_len encoded ) )
        ( string_push_str out ( string_data authority_path ) )
    } { ( string_push_str out ( string_data encoded ) ) }
    ^ out
}

// ── Char-class predicates ───────────────────────────────────────

@ __is_ident_byte i c → b {
    ? & >= c 65 <= c 90 { ^ T } {}
    ? & >= c 97 <= c 122 { ^ T } {}
    ? & >= c 48 <= c 57 { ^ T } {}
    ? == c 95 { ^ T } {}
    ^ F
}

@ __is_ident_start i c → b {
    ? & >= c 65 <= c 90 { ^ T } {}
    ? & >= c 97 <= c 122 { ^ T } {}
    ? == c 95 { ^ T } {}
    ^ F
}

@ __is_space i c → b {
    | | | == c 32 == c 9 == c 13 == c 11
}

// ── Tiny string helpers (local-use only) ──────────────────────────

// The view forms take a string the caller measured once — what a scan
// over a document needs; the string forms measure their argument per call,
// for the short ones (a line, a URI, a definition record).
@ __index_of_byte_v ( Slice u ) str_v i from i to i target → i {
    : ~ i k from
    ~ < k to {
        ? == ( slice_byte str_v k ) target { ^ k } {}
        = k + k 1
    }
    ^ - 0 1
}

@ __index_of_byte s str i from i to i target → i {
    ^ ( __index_of_byte_v ( slice_of_str str ) from to target )
}

@ __substr_v ( Slice u ) str_v i from i to → String {
    : String out ( string_with_cap - to from )
    : ~ i k from
    ~ < k to {
        ( string_push_char out ( slice_byte str_v k ) )
        = k + k 1
    }
    ^ out
}

@ __substr s str i from i to → String {
    ^ ( __substr_v ( slice_of_str str ) from to )
}

@ __string_starts_with String str s prefix → b {
    : ( Slice u ) prefix_v ( slice_of_str prefix )
    : i n ( nurl_str_len prefix )
    ? > n ( string_len str ) { ^ F } {}
    : ~ i k 0
    ~ < k n {
        ? != ( string_get str k ) ( slice_byte prefix_v k ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// ── Compile + collect diagnostics ─────────────────────────────────
//
// The compiler owns source loading and import identity. stdin carries the
// current buffer; the path remains the document's real logical filename.
// No shared temp files, original-file writes or renamed-source imports.

@ __init_option Json params s key → String {
    ?? ( json_obj_get params `initializationOptions` ) {
        T options → {
            ?? ( json_obj_get options key ) {
                T value → { ^ ( string_from ( json_str_data value ) ) }
                F → {}
            }
        }
        F → {}
    }
    ^ ( string_new )
}

@ __tool_directory s command → String {
    : Path path ( path_new command )
    : ?Path canonical ( path_canonical path )
    ?? canonical {
        T real → {
            : String dir ( path_dirname ( path_str real ) )
            ^ dir
        }
        F → { ^ ( path_dirname command ) }
    }
}

@ __is_executable s path → b {
    : i mode ? == ( posix_const `PATH_LIST_SEPARATOR` ) 59 0 1
    ^ & == ( nurl_path_type_follow path ) 1 == ( access path # i32 mode ) # i32 0
}

@ __resolve_tool Json params s key s envname s name → String {
    : String explicit ( __init_option params key )
    ? > ( string_len explicit ) 0 { ^ explicit } {}
    : String configured ( env_var_or envname `` )
    ? > ( string_len configured ) 0 { ^ configured } {}
    : s self ( nurl_argv 0 )
    ? | >= ( nurl_str_find self `/` ) 0 >= ( nurl_str_find self `\\` ) 0 {
        : String dir ( __tool_directory self )
        : String candidate ( path_join ( string_data dir ) name )
        ? ( __is_executable ( string_data candidate ) ) { ^ candidate } {}
        : String exe ( string_from ( nurl_str_cat ( string_data candidate ) `.exe` ) )
        ? ( __is_executable ( string_data exe ) ) { ^ exe } {}
    } {}
    ^ ( string_from name )  // process_run performs the platform PATH search
}

// Resolve PATH before selecting the workspace, preserving both relative
// PATH entries and the installed compiler's directory for stdlib discovery.
@ __stable_command s command → String {
    ? ( path_is_absolute command ) { ^ ( string_from command ) } {}
    : ~ s selected ( nurl_str_cat command `` )
    ? & < ( nurl_str_find command `/` ) 0 < ( nurl_str_find command `\\` ) 0 {
        : String paths ( env_var_or `PATH` `` )
        : i sep ( posix_const `PATH_LIST_SEPARATOR` )
        : i n ( string_len paths )
        : ~ i pos 0
        : ~ b found F
        ~ & <= pos n ! found {
            : i next ( __index_of_byte_v ( string_bytes paths ) pos n sep )
            : i end ? < next 0 n next
            : String dir ( __substr_v ( string_bytes paths ) pos end )
            : String candidate ( path_join ( string_data dir ) command )
            : ~ i trial 0
            ~ & < trial ? == sep 59 2 1 ! found {
                : s name ? == trial 0 ( nurl_str_cat ( string_data candidate ) `` ) ( nurl_str_cat ( string_data candidate ) `.exe` )
                ? ( __is_executable name ) {
                    = selected ( nurl_str_cat name `` ) = found T
                } {}
                = trial + trial 1
            }
            = pos ? < next 0 + n 1 + next 1
        }
        ? ! found { ^ ( string_from command ) } {}
    } {}
    ? ( path_is_absolute selected ) { ^ ( string_from selected ) } {}
    ?? ( env_cwd ) {
        T cwd → {
            : String absolute ( path_join ( string_data cwd ) selected )
            ^ absolute
        }
        F _ → { ^ ( string_from selected ) }
    }
}

@ __configure_tools Json params → v {
    : String compiler_config ( __resolve_tool params `compilerPath` `NURLC` `nurlc` )
    : String formatter_config ( __resolve_tool params `formatterPath` `NURLFMT` `nurlfmt` )
    : String compiler ( __stable_command ( string_data compiler_config ) )
    : String formatter ( __stable_command ( string_data formatter_config ) )
    ( lsp_def LtTools `compiler` ( string_data compiler ) )
    ( lsp_def LtTools `formatter` ( string_data formatter ) )
    ( lsp_def LtTools `compiler_checked` `` )
    ( lsp_def LtTools `compiler_error` `` )
    : String root ( __init_option params `stdlibRoot` )
    ? > ( string_len root ) 0 { : !v IoErr _set ( env_set `NURL_STDLIB` ( string_data root ) ) } {
        : String existing ( env_var_or `NURL_STDLIB` `` )
        ? == ( string_len existing ) 0 {
            : String dir ( __tool_directory ( string_data compiler ) )
            : String prefix ( path_dirname ( string_data dir ) )
            : String stdlib ( path_join ( string_data prefix ) `stdlib` )
            ? ( file_exists ( string_data stdlib ) ) { : !v IoErr _set ( env_set `NURL_STDLIB` ( string_data prefix ) ) } {}
        } {}
    }
}

@ __compiler_error → s {
    : s workspace_error ( lsp_get LtTools `workspace_error` )
    ? > ( nurl_str_len workspace_error ) 0 { ^ workspace_error } {}
    ? == 0 ( nurl_str_len ( lsp_get LtTools `compiler_checked` ) ) {
        ( lsp_def LtTools `compiler_error` `` )
        : s compiler ( lsp_get LtTools `compiler` )
        : !Output ProcessErr result ( process_run1 compiler `--help` )
        ?? result {
            F e → { ( lsp_def LtTools `compiler_error` ( nurl_str_cat3 `cannot execute compiler '` compiler ( nurl_str_cat `': ` ( process_err_name e ) ) ) ) }
            T out → {
                ? | ! ( output_success out ) | < ( nurl_str_find ( output_stdout out ) `--stdin` ) 0 < ( nurl_str_find ( output_stdout out ) `--check` ) 0 {
                    ( lsp_def LtTools `compiler_error` ( nurl_str_cat3 `compiler '` compiler `' does not support --stdin and --check; rebuild or select a matching toolchain` ) )
                } {}
            }
        }
        ? == 0 ( nurl_str_len ( lsp_get LtTools `compiler_error` ) ) {
            ( lsp_def LtTools `compiler_checked` `1` )
        } {}
    } {}
    ^ ( lsp_get LtTools `compiler_error` )
}

@ __compile_diagnostics s uri s content → Json {
    : Json diags ( json_arr_new )
    : s error ( __compiler_error )
    ? != 0 ( nurl_str_len error ) {
        ( json_arr_push diags ( __build_diagnostic 1 1 1 error ) )
        ^ diags
    } {}
    : String path ( __uri_to_path uri )

    // `--lint` enables the unused-binding / unused-private-function
    // warnings; they ride out on stderr in the same `file:line:col:
    // warning:` shape the diag parser already understands.
    : ( Vec s ) nc_args ( vec_with_cap [s] 5 )
    ( vec_push [s] nc_args `--lint` )
    ( vec_push [s] nc_args `--stdin` )
    ( vec_push [s] nc_args `--check` )
    ( vec_push [s] nc_args `--` )
    ( vec_push [s] nc_args ( string_data path ) )
    : s compiler ( lsp_get LtTools `compiler` )
    : !Output ProcessErr pr ( process_run compiler nc_args content )
    ?? pr {
        F e → { ( json_arr_push diags ( __build_diagnostic 1 1 1 ( nurl_str_cat `cannot execute compiler: ` ( process_err_name e ) ) ) ) }
        T out → {
            : s stderr_s ( output_stderr out )
            : ( Slice u ) stderr_v ( slice_of_str stderr_s )
            : i n . stderr_v len
            : ~ i pos 0
            : ~ b reported_error F
            ~ < pos n {
                : i nl ( __index_of_byte_v stderr_v pos n 10 )
                : i end ? < nl 0 n nl
                : String line ( __substr_v stderr_v pos end )
                : ?Json dr ( __parse_diag_line ( string_data line ) ( string_data path ) content )
                ?? dr {
                    T d → {
                        ?? ( json_obj_get d `severity` ) {
                            T severity → { ? == ( json_as_int severity ) 1 { = reported_error T } {} }
                            F → {}
                        }
                        ( json_arr_push diags d )
                    }
                    F _ → {}
                }
                = pos ? < nl 0 n + nl 1
            }
            ? & ! ( output_success out ) ! reported_error {
                ( json_arr_push diags ( __build_diagnostic 1 1 1 ( nurl_str_cat3 `compiler failed: ` ( nurl_str_int ( output_exit_code out ) ) ( nurl_str_cat `\n` stderr_s ) ) ) )
            } {}
        }
    }

    ^ diags
}

// ── Decl scanner + index ──────────────────────────────────────────
//
// Line-oriented walk over the file content. Tracks brace depth so
// declarations inside struct bodies / fn bodies don't shadow the
// top-level scan. Recognises:
//   pub? @ name             → fn-decl
//   pub? : ~? Name { ...    → struct-decl (Name is IDENT)
//   pub? : | Name { ...     → enum-decl + every IDENT inside the body
//   pub? : ~? TYPE_KW NAME  → const-decl
//   & `lib` @ name          → FFI fn
//
// Each registered decl writes `g_defs[name] = "<uri>\t<line>"` (1-based
// line, matching the editor's view). Same-name collisions are
// last-write-wins for the MVP.

// LSP SymbolKind values used by this server:
//   12 = Function   23 = Struct   10 = Enum   22 = EnumMember
//   14 = Constant
@ __register_def String outline s name s uri i line i kind → v {
    // g_defs entry: "uri\tline\tkind"
    : String val ( string_with_cap 64 )
    ( string_push_str val uri )
    ( string_push_char val 9 )
    ( string_push_str val ( nurl_str_int line ) )
    ( string_push_char val 9 )
    ( string_push_str val ( nurl_str_int kind ) )
    ( lsp_def LtDefs name ( string_data val ) )

    // The file's outline: a "name\tline\tkind" triplet more. (Grown in place
    // and stored once, by __index_content: a list joined anew for each
    // declaration copies the whole of it each time.)
    ? > ( string_len outline ) 0 { ( string_push_char outline 9 ) } {}
    ( string_push_str outline name )
    ( string_push_char outline 9 )
    ( string_push_int outline line )
    ( string_push_char outline 9 )
    ( string_push_int outline kind )

    // First-time-seen → one more of the numbered names. Skipped on
    // duplicates so the iterator stays linear-bounded by distinct
    // names rather than register-call count.
    ? == 0 ( nurl_str_len ( lsp_get LtAllNames name ) ) {
        ( lsp_def LtAllNames name `1` )
        : i n ( nurl_str_to_int ( lsp_get LtAllNames `:n` ) )
        ( lsp_def LtAllNames ( nurl_str_cat `:` ( nurl_str_int n ) ) name )
        ( lsp_def LtAllNames `:n` ( nurl_str_int + n 1 ) )
    } {}
}

// Every name declared in the files read so far, tab-separated.
@ __all_names → String {
    : String out ( string_new )
    : i n ( nurl_str_to_int ( lsp_get LtAllNames `:n` ) )
    : ~ i k 0
    ~ < k n {
        ? > k 0 { ( string_push_char out 9 ) } {}
        ( string_push_str out ( lsp_get LtAllNames ( nurl_str_cat `:` ( nurl_str_int k ) ) ) )
        = k + k 1
    }
    ^ out
}

// Skip leading whitespace; return new position. `src_v` is the document
// measured once by the caller: these two run per token, and measuring the
// document here would make indexing it quadratic.
@ __skip_ws ( Slice u ) src_v i pos i n → i {
    : ~ i p pos
    ~ & < p n ( __is_space ( slice_byte src_v p ) ) {
        = p + p 1
    }
    ^ p
}

// Read an IDENT starting at pos. Returns its end position; the name
// itself is the slice [pos..end). Empty (end == pos) when the byte
// at pos isn't an ident-start.
@ __scan_ident ( Slice u ) src_v i pos i n → i {
    ? >= pos n { ^ pos } {}
    : i first ( slice_byte src_v pos )
    ? ! ( __is_ident_start first ) { ^ pos } {}
    : ~ i p + pos 1
    ~ & < p n ( __is_ident_byte ( slice_byte src_v p ) ) {
        = p + p 1
    }
    ^ p
}

// Is `s` one of NURL's single-token type keywords? Used to
// distinguish `: TYPE_KW NAME val` (const) from `: NAME { ... }`
// (struct).
@ __is_type_kw s tok → b {
    ? != 0 ( nurl_str_eq tok `i` ) { ^ T } {}
    ? != 0 ( nurl_str_eq tok `u` ) { ^ T } {}
    ? != 0 ( nurl_str_eq tok `f` ) { ^ T } {}
    ? != 0 ( nurl_str_eq tok `b` ) { ^ T } {}
    ? != 0 ( nurl_str_eq tok `s` ) { ^ T } {}
    ? != 0 ( nurl_str_eq tok `v` ) { ^ T } {}
    ? != 0 ( nurl_str_eq tok `i8` ) { ^ T } {}
    ? != 0 ( nurl_str_eq tok `i16` ) { ^ T } {}
    ? != 0 ( nurl_str_eq tok `i32` ) { ^ T } {}
    ? != 0 ( nurl_str_eq tok `u16` ) { ^ T } {}
    ? != 0 ( nurl_str_eq tok `u32` ) { ^ T } {}
    ? != 0 ( nurl_str_eq tok `u64` ) { ^ T } {}
    ? != 0 ( nurl_str_eq tok `f32` ) { ^ T } {}
    ^ F
}

// Scan `content` of `uri` and register every top-level decl in
// g_defs. The walker is character-oriented (not regex) so that
// brace-depth tracking + backtick strings + `//` comments interact
// correctly with decl boundaries.
@ __index_content s uri s content → v {
    : String outline ( string_new )
    : ( Slice u ) content_v ( slice_of_str content )
    : i n ( nurl_str_len content )
    : ~ i pos 0
    : ~ i line 1
    : ~ i depth 0  // {} brace depth
    : ~ i in_string 0  // 1 while inside `…` backtick string
    : ~ i in_comment 0  // 1 while inside // line comment
    : ~ i at_line_start 1
    ~ < pos n {
        : i c ( slice_byte content_v pos )
        ? != in_string 0 {
            ? == c 96 { = in_string 0 } {}
            ? == c 10 { = line + line 1 = at_line_start 1 } {}
            = pos + pos 1
        } {
            ? != in_comment 0 {
                ? == c 10 { = in_comment 0 = line + line 1 = at_line_start 1 } {}
                = pos + pos 1
            } {
                ? == c 96 { = in_string 1 = pos + pos 1 = at_line_start 0 } {
                    ? & == c 47 & < + pos 1 n == ( slice_byte content_v + pos 1 ) 47 {
                        = in_comment 1
                        = pos + pos 2
                    } {
                        ? == c 123 { = depth + depth 1 = pos + pos 1 = at_line_start 0 } {
                            ? == c 125 { = depth - depth 1 = pos + pos 1 = at_line_start 0 } {
                                ? == c 10 { = line + line 1 = at_line_start 1 = pos + pos 1 } {
                                    ? ( __is_space c ) { = pos + pos 1 } {
                                        // Non-whitespace, non-comment, non-string, top-level?
                                        ? & == depth 0 != at_line_start 0 {
                                            // Decl-start scan. A declaration may
                                            // carry any run of the `pub` (v2.0),
                                            // `simd` (v2.6, `simd v4` v2.12),
                                            // `inline` (v2.7) and
                                            // `unsafe` (v2.8) prefixes, in any
                                            // order, so consume
                                            // whatever run precedes the sigil.
                                            //
                                            // This used to read one identifier
                                            // and test `starts_with "pub"` under
                                            // a guard that reduces to `p == 0` —
                                            // so past the first byte of the file
                                            // the prefix was never skipped and
                                            // every `pub @ f` went unindexed:
                                            // no go-to-definition, no symbol, no
                                            // rename, for exactly the functions
                                            // marked as another file's API.
                                            : i sp ( __skip_ws content_v pos n )
                                            : ~ i p sp
                                            : ~ b more T
                                            ~ more {
                                                = more F
                                                : i ie ( __scan_ident content_v p n )
                                                ? > ie p {
                                                    : String tok ( __substr_v content_v p ie )
                                                    : s td ( string_data tok )
                                                    ? | | | != 0 ( nurl_str_eq td `pub` ) != 0 ( nurl_str_eq td `simd` ) != 0 ( nurl_str_eq td `inline` ) != 0 ( nurl_str_eq td `unsafe` ) {
                                                        = p ( __skip_ws content_v ie n )
                                                        = more T
                                                        // `simd v4` (v2.12): the level is
                                                        // part of the prefix.
                                                        ? != 0 ( nurl_str_eq td `simd` ) {
                                                            : i le ( __scan_ident content_v p n )
                                                            ? > le p {
                                                                : String lv ( __substr_v content_v p le )
                                                                ? != 0 ( nurl_str_eq ( string_data lv ) `v4` ) {
                                                                    = p ( __skip_ws content_v le n )
                                                                } {}
                                                            } {}
                                                        } {}
                                                    } {}
                                                } {}
                                            }
                                            ? < p n {
                                                : i c2 ( slice_byte content_v p )
                                                ? == c2 64 {
                                                    // `@ name` — fn decl (SymbolKind 12 Function)
                                                    : i ai ( __skip_ws content_v + p 1 n )
                                                    : i ae ( __scan_ident content_v ai n )
                                                    ? > ae ai {
                                                        : String nm ( __substr_v content_v ai ae )
                                                        ( __register_def outline ( string_data nm ) uri line 12 )
                                                    } {}
                                                } {
                                                    ? == c2 58 {
                                                        // `:` — either struct, enum, or const.
                                                        : ~ i cp ( __skip_ws content_v + p 1 n )
                                                        // Optional `~`
                                                        ? & < cp n == ( slice_byte content_v cp ) 126 {
                                                            = cp ( __skip_ws content_v + cp 1 n )
                                                        } {}
                                                        ? < cp n {
                                                            : i c3 ( slice_byte content_v cp )
                                                            ? == c3 124 {
                                                                // `: | Name { variants }` enum (SymbolKind 10)
                                                                : i ep ( __skip_ws content_v + cp 1 n )
                                                                : i ee ( __scan_ident content_v ep n )
                                                                ? > ee ep {
                                                                    : String nm ( __substr_v content_v ep ee )
                                                                    ( __register_def outline ( string_data nm ) uri line 10 )
                                                                    // Walk the body for variant names.
                                                                    : i bb ( __skip_ws content_v ee n )
                                                                    ? & < bb n == ( slice_byte content_v bb ) 123 {
                                                                        : ~ i wp + bb 1
                                                                        : ~ i body_depth 1
                                                                        : ~ i body_line line
                                                                        ~ & < wp n > body_depth 0 {
                                                                            : i wc ( slice_byte content_v wp )
                                                                            ? == wc 123 { = body_depth + body_depth 1 = wp + wp 1 } {
                                                                                ? == wc 125 { = body_depth - body_depth 1 = wp + wp 1 } {
                                                                                    ? == wc 10 { = body_line + body_line 1 = wp + wp 1 } {
                                                                                        ? ( __is_space wc ) { = wp + wp 1 } {
                                                                                            : i ve ( __scan_ident content_v wp n )
                                                                                            ? > ve wp {
                                                                                                : String vn ( __substr_v content_v wp ve )
                                                                                                // SymbolKind 22 EnumMember
                                                                                                ( __register_def outline ( string_data vn ) uri body_line 22 )
                                                                                                = wp ve
                                                                                            } { = wp + wp 1 }
                                                                                        }
                                                                                    }
                                                                                }
                                                                            }
                                                                        }
                                                                    } {}
                                                                } {}
                                                            } {
                                                                // `: IDENT …` — could be struct OR const.
                                                                : i ne ( __scan_ident content_v cp n )
                                                                ? > ne cp {
                                                                    : String tok ( __substr_v content_v cp ne )
                                                                    ? ( __is_type_kw ( string_data tok ) ) {
                                                                        // const: `: TYPE NAME ...` (SymbolKind 14)
                                                                        : i np ( __skip_ws content_v ne n )
                                                                        : i ke ( __scan_ident content_v np n )
                                                                        ? > ke np {
                                                                            : String nm ( __substr_v content_v np ke )
                                                                            ( __register_def outline ( string_data nm ) uri line 14 )
                                                                        } {}
                                                                    } {
                                                                        // struct: `: Name { ... }` (SymbolKind 23)
                                                                        ( __register_def outline ( string_data tok ) uri line 23 )
                                                                    }
                                                                } {}
                                                            }
                                                        } {}
                                                    } {
                                                        ? == c2 38 {
                                                            // `& \`lib\` @ name` FFI (SymbolKind 12 Function)
                                                            : i ap ( __index_of_byte_v content_v + p 1 n 64 )
                                                            ? >= ap 0 {
                                                                : i nm_s ( __skip_ws content_v + ap 1 n )
                                                                : i nm_e ( __scan_ident content_v nm_s n )
                                                                ? > nm_e nm_s {
                                                                    : String nm ( __substr_v content_v nm_s nm_e )
                                                                    ( __register_def outline ( string_data nm ) uri line 12 )
                                                                } {}
                                                            } {}
                                                        } {}
                                                    }
                                                }
                                            } {}
                                            = at_line_start 0
                                            = pos + pos 1
                                        } {
                                            = pos + pos 1
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    ( lsp_def LtDefsByUri uri ( string_data outline ) )
}

// ── Workspace + transitive import indexing ─────────────────────────

@ __set_workspace_root s root → v {
    ( lsp_def LtIndexed `:root` root )
    = g_workspace_root_set 1
}

@ __get_workspace_root → s {
    ^ ( lsp_get LtIndexed `:root` )
}

// Match the compiler's search. A library path (`stdlib/…`) resolves in the
// selected library only: $NURL_STDLIB, else the workspace (AGORA-1050).
// Any other path is tried beside the importer, then in the workspace, then
// in the installed toolchain. Either retries with .nu only after every
// as-written tier misses.
@ __resolve_import_path s rel s importer → String {
    : String dir ( path_dirname importer )
    : String installed ( env_var_or `NURL_STDLIB` `` )
    : s root ( __get_workspace_root )
    // Read as text first (`./`, `.` and `..` resolved), as the compiler
    // does: `./stdlib/x.nu` is a library path, `stdlib/../x.nu` is not.
    : String norm ( path_normalize rel )
    ? ( __is_library_path ( string_data norm ) ) {
        : s lroot ? > ( string_len installed ) 0 ( string_data installed ) root
        : String exact ( path_join lroot ( string_data norm ) )
        ? ( file_exists ( string_data exact ) ) {
            ^ exact
        } {}
        ? == 0 ( nurl_str_ends rel `.nu` ) {
            : String with_nu ( path_join lroot ( nurl_str_cat ( string_data norm ) `.nu` ) )
            ? ( file_exists ( string_data with_nu ) ) {
                ^ with_nu
            } {}
        } {}
        // A miss answers the library's path, which does not exist: the
        // indexer skips it and never reads a same-named workspace file.
        ^ exact
    } {}
    // Any other relative import is searched under its normalized spelling
    // too: a path that climbed out of stdlib/ is the path it leads to. An
    // absolute one keeps its own, so a UNC root (`\\server\share\…`) is
    // not collapsed into a path on the current drive.
    : s look ? ( path_is_absolute rel ) rel ( string_data norm )
    : ~ i pass 0
    ~ < pass 2 {
        : s name ? == pass 0 ( nurl_str_cat look `` ) ( nurl_str_cat look `.nu` )
        ? ( path_is_absolute name ) {
            ? ( file_exists name ) {
                ^ ( string_from name )
            } {}
        } {
            : String sibling ( path_join ( string_data dir ) name )
            ? ( file_exists ( string_data sibling ) ) {
                ^ sibling
            } {}
            : String local ( path_join root name )
            ? ( file_exists ( string_data local ) ) {
                ^ local
            } {}
            ? > ( string_len installed ) 0 {
                : String shipped ( path_join ( string_data installed ) name )
                ? ( file_exists ( string_data shipped ) ) {
                    ^ shipped
                } {}
            } {}
        }
        ? != 0 ( nurl_str_ends rel `.nu` ) { = pass 2 } { = pass + pass 1 }
    }
    ^ ( string_from look )
}

// `stdlib/…`, or `stdlib\…` as a Windows author may write it.
@ __is_library_path s p → b {
    ? < ( nurl_str_len p ) 7 { ^ F } {}
    : i c ( nurl_str_get p 6 )
    ^ & != 0 ( nurl_str_starts p `stdlib` ) | == c 47 == c 92
}

// Walk `content` and collect every `$ `path`` import as raw relative
// paths. Returns an OWNED Vec[String].
@ __collect_imports s content → ( Vec String ) {
    : ( Slice u ) content_v ( slice_of_str content )
    : ( Vec String ) out ( vec_new [String] )
    : i n ( nurl_str_len content )
    : ~ i pos 0
    : ~ i in_string 0
    : ~ i in_comment 0
    : ~ i prev_was_dollar 0
    ~ < pos n {
        : i c ( slice_byte content_v pos )
        ? != in_string 0 {
            ? == c 96 { = in_string 0 } {}
            = pos + pos 1
        } {
            ? != in_comment 0 {
                ? == c 10 { = in_comment 0 } {}
                = pos + pos 1
            } {
                ? == c 96 {
                    ? != prev_was_dollar 0 {
                        // Capture path until matching backtick.
                        : ~ i ep + pos 1
                        ~ & < ep n != ( slice_byte content_v ep ) 96 {
                            = ep + ep 1
                        }
                        ? < ep n {
                            : String path ( __substr_v content_v + pos 1 ep )
                            ( vec_push [String] out path )
                            = pos + ep 1
                        } { = pos n }
                        = prev_was_dollar 0
                    } {
                        = in_string 1
                        = pos + pos 1
                    }
                } {
                    ? & == c 47 & < + pos 1 n == ( slice_byte content_v + pos 1 ) 47 {
                        = in_comment 1
                        = pos + pos 2
                        = prev_was_dollar 0
                    } {
                        ? == c 36 { = prev_was_dollar 1 = pos + pos 1 } {
                            ? ( __is_space c ) { = pos + pos 1 } {
                                = prev_was_dollar 0
                                = pos + pos 1
                            }
                        }
                    }
                }
            }
        }
    }
    ^ out
}

// Indexing must tolerate unreadable, removed or missing import files.
// read_file reports an error without a check/open race or exiting the server.
@ __read_if_exists s path → s {
    ?? ( read_file path ) {
        T text → {
            : s owned ( nurl_str_cat ( string_data text ) `` )
            ^ owned
        }
        F _ → { ^ ( nurl_str_cat `` `` ) }
    }
}

// Index one absolute path. Reads the file, marks it indexed, scans
// for top-level decls, and recurses into its imports. Dedup via
// g_indexed so cycles + diamonds visit each file once.
@ __index_path s abs_path → v {
    : s marker ( lsp_get LtIndexed abs_path )
    ? == 0 ( nurl_str_len marker ) {
        ( lsp_def LtIndexed abs_path `1` )
        : s open_uri ( lsp_get LtDocs ( nurl_str_cat `:path:` abs_path ) )
        : s content ? > ( nurl_str_len open_uri ) 0
        ( lsp_get LtDocs open_uri ) ( __read_if_exists abs_path )
        ? > ( nurl_str_len content ) 0 {
            : String uri ? > ( nurl_str_len open_uri ) 0 ( string_from open_uri ) ( __path_to_uri abs_path )
            ( __index_content ( string_data uri ) content )
            : ( Vec String ) imports ( __collect_imports content )
            : i nimp ( vec_len [String] imports )
            : ~ i k 0
            ~ < k nimp {
                : ?String pk ( vec_get [String] imports k )
                ?? pk {
                    T pv → {
                        : String abs ( __resolve_import_path ( string_data pv ) abs_path )
                        ( __index_path ( string_data abs ) )
                    }
                    F _ → {}
                }
                = k + k 1
            }
        } {}
    } {}
}

// Index the given URI + its full import transitive closure. Resets
// dedup-set only for re-indexing of an already-known URI; new URIs
// are added incrementally.
@ __index_uri s uri → v {
    : String path ( __uri_to_path uri )
    // Force re-index of this file (didChange) by clearing its dedup
    // flag first; imports remain cached. Also reset the TSV slot so
    // re-indexing replaces rather than appends — otherwise outline
    // entries would double on every keystroke.
    ( lsp_def LtDocs ( nurl_str_cat `:path:` ( string_data path ) ) uri )
    ( lsp_def LtIndexed ( string_data path ) `` )
    ( lsp_def LtDefsByUri uri `` )
    ( __index_path ( string_data path ) )
}

// ── Document state + handlers ─────────────────────────────────────

@ __publish_diagnostics s uri Json diags → v {
    : Json params ( json_obj_new )
    ( json_obj_set params `uri` ( json_str_lit uri ) )
    ( json_obj_set params `diagnostics` diags )
    : Json note ( __make_notification `textDocument/publishDiagnostics` params )
    ( write_message note )
}

// Re-run diagnostics for `uri` using its current stored text. Called
// from didOpen / didChange after the store mutates.
@ __recompile_and_publish s uri → v {
    : s text ( lsp_get LtDocs uri )
    : Json diags ( __compile_diagnostics uri text )
    // Unused-import warnings arrive from `nurlc --lint` itself (it
    // attributes every decl to its defining file and tracks which file
    // references what), so no LSP-side text heuristic is layered on
    // top — one source of truth, no duplicate diagnostics.
    ( __publish_diagnostics uri diags )
}

// Extract `uri` from params.textDocument.uri. Returns "" on a
// malformed envelope.
@ __extract_uri Json params → s {
    : ?Json td ( json_obj_get params `textDocument` )
    ^ ?? td {
        T t → {
            : ?Json u ( json_obj_get t `uri` )
            ^ ?? u {
                T uj → ( json_str_data uj )
                F _ → ``
            }
        }
        F _ → ``
    }
}

@ __handle_did_open Json params → v {
    : s uri ( __extract_uri params )
    ? > ( nurl_str_len uri ) 0 {
        : ?Json td ( json_obj_get params `textDocument` )
        ?? td {
            T t → {
                : ?Json txt ( json_obj_get t `text` )
                ?? txt {
                    T tj → {
                        ( lsp_def LtDocs uri ( json_str_data tj ) )
                        ( __track_doc_uri uri )
                        ( __index_uri uri )
                        ( __recompile_and_publish uri )
                    }
                    F _ → {}
                }
            }
            F _ → {}
        }
    } {}
}

@ __handle_did_change Json params → v {
    : s uri ( __extract_uri params )
    ? > ( nurl_str_len uri ) 0 {
        // Full-sync mode: params.contentChanges is a one-element array
        // whose [0].text is the entire new buffer. (Incremental sync
        // would deliver edit ranges; not enabled in v1.)
        : ?Json cc ( json_obj_get params `contentChanges` )
        ?? cc {
            T arr → {
                ? > ( json_arr_len arr ) 0 {
                    : ?Json e0 ( json_arr_get arr 0 )
                    ?? e0 {
                        T ej → {
                            : ?Json txt ( json_obj_get ej `text` )
                            ?? txt {
                                T tj → {
                                    ( lsp_def LtDocs uri ( json_str_data tj ) )
                                    ( __index_uri uri )
                                    ( __recompile_and_publish uri )
                                }
                                F _ → {}
                            }
                        }
                        F _ → {}
                    }
                } {}
            }
            F _ → {}
        }
    } {}
}

@ __handle_did_close Json params → v {
    : s uri ( __extract_uri params )
    ? > ( nurl_str_len uri ) 0 {
        // Clear stored content + clear client-side diagnostics.
        ( lsp_def LtDocs uri `` )
        : String path ( __uri_to_path uri )
        ( lsp_def LtDocs ( nurl_str_cat `:path:` ( string_data path ) ) `` )
        ( __publish_diagnostics uri ( json_arr_new ) )
    } {}
}

// ── Position → IDENT-token ───────────────────────────────────────
//
// Given `(content, line, character)` (LSP coordinates: 0-based both
// axes), find the IDENT token under the cursor. Walks the file once
// to advance to the right line, then expands left + right on the
// ident-byte predicate. Returns None when the position falls on
// whitespace, punctuation, or past the end of file.

@ __token_at s content i line i col → ?String {
    : ( Slice u ) content_v ( slice_of_str content )
    : i n ( nurl_str_len content )
    // Advance to the start of `line`.
    : ~ i pos 0
    : ~ i cur_line 0
    ~ & < pos n < cur_line line {
        ? == ( slice_byte content_v pos ) 10 { = cur_line + cur_line 1 } {}
        = pos + pos 1
    }
    // pos is now at the start of `line`. Advance by UTF-16 code units,
    // stopping at newline.
    : i line_start pos
    : ~ i k 0
    ~ & & < pos n != ( slice_byte content_v pos ) 10 < k col {
        : i c ( slice_byte content_v pos )
        ? | < c 128 >= c 192 { = k + k ? >= c 240 2 1 } {}
        = pos + pos 1
        ~ & < pos n & >= ( slice_byte content_v pos ) 128 < ( slice_byte content_v pos ) 192 { = pos + pos 1 }
    }
    ? >= pos n { ^ @ ?String { F } } {}
    : i c ( slice_byte content_v pos )
    ? == c 10 { ^ @ ?String { F } } {}
    ? ! ( __is_ident_byte c ) { ^ @ ?String { F } } {}
    // Expand left.
    : ~ i lo pos
    ~ & > lo line_start ( __is_ident_byte ( slice_byte content_v - lo 1 ) ) {
        = lo - lo 1
    }
    // Expand right.
    : ~ i hi + pos 1
    ~ & < hi n ( __is_ident_byte ( slice_byte content_v hi ) ) {
        = hi + hi 1
    }
    ^ @ ?String { T ( __substr_v content_v lo hi ) }
}

// ── Definition handler ──────────────────────────────────────────
//
// `params.textDocument.uri` + `params.position.{line,character}`.
// Look up the IDENT under the cursor in the stored document, query
// g_defs, return an LSP Location. Null when there's no token or no
// match.

@ __handle_definition Json id Json params → v {
    : s uri ( __extract_uri params )
    : ~ Json result ( json_null )
    ? > ( nurl_str_len uri ) 0 {
        : ?Json pos_o ( json_obj_get params `position` )
        ?? pos_o {
            T pos_j → {
                : ?Json ln_o ( json_obj_get pos_j `line` )
                : ?Json ch_o ( json_obj_get pos_j `character` )
                ?? ln_o {
                    T ln_j → {
                        ?? ch_o {
                            T ch_j → {
                                : ?i line_p ( json_num_as_i ln_j )
                                : ?i col_p ( json_num_as_i ch_j )
                                ?? line_p {
                                    T ln → {
                                        ?? col_p {
                                            T cn → {
                                                : s content ( lsp_get LtDocs uri )
                                                ? > ( nurl_str_len content ) 0 {
                                                    : ?String tk ( __token_at content ln cn )
                                                    ?? tk {
                                                        T name → {
                                                            : s defs_val ( lsp_get LtDefs ( string_data name ) )
                                                            ? > ( nurl_str_len defs_val ) 0 {
                                                                // value is "uri\tline"
                                                                : i n ( nurl_str_len defs_val )
                                                                : i tab ( __index_of_byte defs_val 0 n 9 )
                                                                ? >= tab 0 {
                                                                    : String def_uri ( __substr defs_val 0 tab )
                                                                    // line ends at the next tab (kind follows) or at EOS
                                                                    : i tab2 ( __index_of_byte defs_val + tab 1 n 9 )
                                                                    : i line_end ? >= tab2 0 tab2 n
                                                                    : String line_str ( __substr defs_val + tab 1 line_end )
                                                                    : !i ParseErr lr ( string_to_int line_str )
                                                                    ?? lr {
                                                                        T def_line → {
                                                                            // Convert compiler 1-based line to LSP 0-based.
                                                                            : i lz - def_line 1
                                                                            : Json range ( json_obj_new )
                                                                            ( json_obj_set range `start` ( __build_position lz 0 ) )
                                                                            ( json_obj_set range `end` ( __build_position lz 0 ) )
                                                                            : Json loc ( json_obj_new )
                                                                            ( json_obj_set loc `uri` ( json_str_lit ( string_data def_uri ) ) )
                                                                            ( json_obj_set loc `range` range )
                                                                            = result loc
                                                                        }
                                                                        F _ → {}
                                                                    }
                                                                } {}
                                                            } {}
                                                        }
                                                        F _ → {}
                                                    }
                                                } {}
                                            }
                                            F _ → {}
                                        }
                                    }
                                    F _ → {}
                                }
                            }
                            F _ → {}
                        }
                    }
                    F _ → {}
                }
            }
            F _ → {}
        }
    } {}
    : Json resp ( __make_response id result )
    ( write_message resp )
}

// ── Document outline (textDocument/documentSymbol) ──────────────
//
// Reads the precomputed g_defs_by_uri TSV ("name\tline\tkind" triplets,
// one per top-level decl in source order) and emits a flat
// SymbolInformation[] array. We pick the flat form over the recursive
// DocumentSymbol[] because (a) NURL's decls are uniformly top-level,
// (b) flat SymbolInformation has been supported by every LSP client
// since the protocol's first revision, and (c) the editor's outline
// renders both identically for a single-file structure.

@ __build_symbol_information s name s uri i line i kind → Json {
    : Json range ( json_obj_new )
    // Convert compiler 1-based to LSP 0-based.
    : i lz - line 1
    ( json_obj_set range `start` ( __build_position lz 0 ) )
    ( json_obj_set range `end` ( __build_position lz 0 ) )
    : Json loc ( json_obj_new )
    ( json_obj_set loc `uri` ( json_str_lit uri ) )
    ( json_obj_set loc `range` range )
    : Json sym ( json_obj_new )
    ( json_obj_set sym `name` ( json_str_lit name ) )
    ( json_obj_set sym `kind` ( json_int kind ) )
    ( json_obj_set sym `location` loc )
    ^ sym
}

@ __handle_document_symbol Json id Json params → v {
    : Json result ( json_arr_new )
    : s uri ( __extract_uri params )
    ? > ( nurl_str_len uri ) 0 {
        : s tsv ( lsp_get LtDefsByUri uri )
        : ( Slice u ) tsv_v ( slice_of_str tsv )
        : i n . tsv_v len
        : ~ i pos 0
        ~ < pos n {
            // Each triplet = name \t line \t kind separated by tabs;
            // triplets in the TSV are also tab-separated. Read three
            // tab-delimited fields, build a SymbolInformation, append.
            : i t1 ( __index_of_byte_v tsv_v pos n 9 )
            ? < t1 0 { = pos n } {
                : i t2 ( __index_of_byte_v tsv_v + t1 1 n 9 )
                ? < t2 0 { = pos n } {
                    : i t3 ( __index_of_byte_v tsv_v + t2 1 n 9 )
                    : i end ? >= t3 0 t3 n
                    : String name ( __substr_v tsv_v pos t1 )
                    : String line_s ( __substr_v tsv_v + t1 1 t2 )
                    : String kind_s ( __substr_v tsv_v + t2 1 end )
                    : !i ParseErr lr ( string_to_int line_s )
                    : !i ParseErr kr ( string_to_int kind_s )
                    ?? lr {
                        T ln → {
                            ?? kr {
                                T kn → {
                                    : Json sym ( __build_symbol_information ( string_data name ) uri ln kn )
                                    ( json_arr_push result sym )
                                }
                                F _ → {}
                            }
                        }
                        F _ → {}
                    }
                    = pos ? >= t3 0 + t3 1 n
                }
            }
        }
    } {}
    : Json resp ( __make_response id result )
    ( write_message resp )
}

// ── Hover (textDocument/hover) ───────────────────────────────────
//
// Same token-at-cursor + g_defs lookup as go-to-def, but the
// response carries a Markdown popup with the decl kind, the
// signature line from the source, and the file:line location. The
// signature is pulled live from the def-file via nurl_read_file
// (cheap; the file was already indexed once on didOpen so the OS
// page cache is warm).

@ __kind_label i kind → s {
    ? == kind 12 { ^ `function` } {}
    ? == kind 23 { ^ `struct` } {}
    ? == kind 10 { ^ `enum` } {}
    ? == kind 22 { ^ `enum variant` } {}
    ? == kind 14 { ^ `constant` } {}
    ^ `symbol`
}

// Extract the LSP-spec line `line0` (0-based) from `content`. Returns
// the line with any leading whitespace and the trailing newline
// stripped, so the result drops cleanly into a fenced code block.
@ __extract_source_line s content i line0 → String {
    : ( Slice u ) content_v ( slice_of_str content )
    : i n ( nurl_str_len content )
    : ~ i pos 0
    : ~ i cur 0
    ~ & < pos n < cur line0 {
        ? == ( slice_byte content_v pos ) 10 { = cur + cur 1 } {}
        = pos + pos 1
    }
    // Trim leading spaces / tabs.
    ~ & < pos n | == ( slice_byte content_v pos ) 32 == ( slice_byte content_v pos ) 9 {
        = pos + pos 1
    }
    : ~ i ep pos
    ~ & < ep n != ( slice_byte content_v ep ) 10 {
        = ep + ep 1
    }
    // Also trim trailing \r if present (CRLF files).
    ? & > ep pos == ( slice_byte content_v - ep 1 ) 13 { = ep - ep 1 } {}
    ^ ( __substr_v content_v pos ep )
}

// Find the basename slot in `path` (everything after the last '/').
// Returns an OWNED String. For `file:///x/y/lib.nu` the caller should
// __uri_to_path first.
@ __basename s path → String {
    : ( Slice u ) path_v ( slice_of_str path )
    : i n ( nurl_str_len path )
    : ~ i last - 0 1
    : ~ i k 0
    ~ < k n {
        ? == ( slice_byte path_v k ) 47 { = last k } {}
        = k + k 1
    }
    : i start ? >= last 0 + last 1 0
    ^ ( __substr path start n )
}

@ __handle_hover Json id Json params → v {
    : ~ Json result ( json_null )
    : s uri ( __extract_uri params )
    ? > ( nurl_str_len uri ) 0 {
        : ?Json pos_o ( json_obj_get params `position` )
        ?? pos_o {
            T pos_j → {
                : ?Json ln_o ( json_obj_get pos_j `line` )
                : ?Json ch_o ( json_obj_get pos_j `character` )
                ?? ln_o {
                    T ln_j → {
                        ?? ch_o {
                            T ch_j → {
                                : ?i line_p ( json_num_as_i ln_j )
                                : ?i col_p ( json_num_as_i ch_j )
                                ?? line_p {
                                    T ln → {
                                        ?? col_p {
                                            T cn → {
                                                : s content ( lsp_get LtDocs uri )
                                                ? > ( nurl_str_len content ) 0 {
                                                    : ?String tk ( __token_at content ln cn )
                                                    ?? tk {
                                                        T name → {
                                                            : s defs_val ( lsp_get LtDefs ( string_data name ) )
                                                            ? > ( nurl_str_len defs_val ) 0 {
                                                                : i dn ( nurl_str_len defs_val )
                                                                : i t1 ( __index_of_byte defs_val 0 dn 9 )
                                                                : i t2 ( __index_of_byte defs_val + t1 1 dn 9 )
                                                                ? & >= t1 0 >= t2 0 {
                                                                    : String def_uri ( __substr defs_val 0 t1 )
                                                                    : String line_s ( __substr defs_val + t1 1 t2 )
                                                                    : String kind_s ( __substr defs_val + t2 1 dn )
                                                                    : !i ParseErr lr ( string_to_int line_s )
                                                                    : !i ParseErr kr ( string_to_int kind_s )
                                                                    ?? lr {
                                                                        T def_line → {
                                                                            ?? kr {
                                                                                T def_kind → {
                                                                                    // Read def-file content, pull the
                                                                                    // signature line, format Markdown.
                                                                                    : String def_path ( __uri_to_path ( string_data def_uri ) )
                                                                                    : s def_content ( __read_if_exists ( string_data def_path ) )
                                                                                    : String sig ( __extract_source_line def_content - def_line 1 )
                                                                                    : String base ( __basename ( string_data def_path ) )

                                                                                    // Build Markdown popup. Backtick (96)
                                                                                    // and newline (10) added via
                                                                                    // string_push_char because backticks
                                                                                    // delimit NURL string literals.
                                                                                    : String md ( string_with_cap 256 )
                                                                                    ( string_push_str md `**` )
                                                                                    ( string_push_str md ( __kind_label def_kind ) )
                                                                                    ( string_push_str md `** ` )
                                                                                    ( string_push_char md 96 )
                                                                                    ( string_push_str md ( string_data name ) )
                                                                                    ( string_push_char md 96 )
                                                                                    ( string_push_char md 10 )
                                                                                    ( string_push_char md 10 )
                                                                                    ( string_push_char md 96 )
                                                                                    ( string_push_char md 96 )
                                                                                    ( string_push_char md 96 )
                                                                                    ( string_push_str md `nurl` )
                                                                                    ( string_push_char md 10 )
                                                                                    ( string_push_str md ( string_data sig ) )
                                                                                    ( string_push_char md 10 )
                                                                                    ( string_push_char md 96 )
                                                                                    ( string_push_char md 96 )
                                                                                    ( string_push_char md 96 )
                                                                                    ( string_push_char md 10 )
                                                                                    ( string_push_char md 10 )
                                                                                    ( string_push_str md `*Defined in ` )
                                                                                    ( string_push_char md 96 )
                                                                                    ( string_push_str md ( string_data base ) )
                                                                                    ( string_push_char md 58 )
                                                                                    ( string_push_str md ( nurl_str_int def_line ) )
                                                                                    ( string_push_char md 96 )
                                                                                    ( string_push_char md 42 )

                                                                                    : Json contents ( json_obj_new )
                                                                                    ( json_obj_set contents `kind` ( json_str_lit `markdown` ) )
                                                                                    ( json_obj_set contents `value` ( json_str_lit ( string_data md ) ) )
                                                                                    : Json hov ( json_obj_new )
                                                                                    ( json_obj_set hov `contents` contents )
                                                                                    = result hov

                                                                                }
                                                                                F _ → {}
                                                                            }
                                                                        }
                                                                        F _ → {}
                                                                    }
                                                                } {}
                                                            } {}
                                                        }
                                                        F _ → {}
                                                    }
                                                } {}
                                            }
                                            F _ → {}
                                        }
                                    }
                                    F _ → {}
                                }
                            }
                            F _ → {}
                        }
                    }
                    F _ → {}
                }
            }
            F _ → {}
        }
    } {}
    : Json resp ( __make_response id result )
    ( write_message resp )
}

// ── Completion (textDocument/completion) ────────────────────────
//
// Returns every known symbol whose name starts with the IDENT-prefix
// immediately to the left of the cursor (or every symbol when the
// cursor is at an ident boundary). The editor filters further on its
// side as the user keeps typing.
//
// CompletionItemKind differs from SymbolKind despite the close
// resemblance — both enums are part of the LSP spec but the integer
// values aren't aligned. `__completion_kind` maps SymbolKind →
// CompletionItemKind for the five kinds we emit.

@ __completion_kind i symbol_kind → i {
    ? == symbol_kind 12 { ^ 3 } {}  // Function
    ? == symbol_kind 23 { ^ 22 } {}  // Struct
    ? == symbol_kind 10 { ^ 13 } {}  // Enum
    ? == symbol_kind 22 { ^ 20 } {}  // EnumMember
    ? == symbol_kind 14 { ^ 21 } {}  // Constant
    ^ 1  // Text fallback
}

// Extract the IDENT-prefix immediately left of `(line, col)`.
// Returns "" when the cursor is on whitespace or after a non-ident
// byte — the LSP client treats an empty prefix as "show everything".
@ __prefix_at s content i line i col → String {
    : ( Slice u ) content_v ( slice_of_str content )
    : i n ( nurl_str_len content )
    : ~ i pos 0
    : ~ i cur_line 0
    ~ & < pos n < cur_line line {
        ? == ( slice_byte content_v pos ) 10 { = cur_line + cur_line 1 } {}
        = pos + pos 1
    }
    : i line_start pos
    : ~ i k 0
    ~ & & < pos n != ( slice_byte content_v pos ) 10 < k col {
        = pos + pos 1
        = k + k 1
    }
    : ~ i lo pos
    ~ & > lo line_start ( __is_ident_byte ( slice_byte content_v - lo 1 ) ) {
        = lo - lo 1
    }
    ^ ( __substr_v content_v lo pos )
}

@ __starts_with s str s prefix → b {
    : ( Slice u ) prefix_v ( slice_of_str prefix )
    : ( Slice u ) str_v ( slice_of_str str )
    : i np ( nurl_str_len prefix )
    ? == np 0 { ^ T } {}
    : i ns ( nurl_str_len str )
    ? > np ns { ^ F } {}
    : ~ i k 0
    ~ < k np {
        ? != ( slice_byte str_v k ) ( slice_byte prefix_v k ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

@ __build_completion_item s name s uri i line i symbol_kind → Json {
    : Json item ( json_obj_new )
    ( json_obj_set item `label` ( json_str_lit name ) )
    ( json_obj_set item `kind` ( json_int ( __completion_kind symbol_kind ) ) )
    : String path ( __uri_to_path uri )
    : String base ( __basename ( string_data path ) )
    : String detail ( string_with_cap 64 )
    ( string_push_str detail ( __kind_label symbol_kind ) )
    ( string_push_str detail ` (` )
    ( string_push_str detail ( string_data base ) )
    ( string_push_char detail 58 )
    ( string_push_str detail ( nurl_str_int line ) )
    ( string_push_char detail 41 )
    ( json_obj_set item `detail` ( json_str_lit ( string_data detail ) ) )
    ^ item
}

@ __handle_completion Json id Json params → v {
    : Json items ( json_arr_new )
    : s uri ( __extract_uri params )
    ? > ( nurl_str_len uri ) 0 {
        : ?Json pos_o ( json_obj_get params `position` )
        ?? pos_o {
            T pos_j → {
                : ?Json ln_o ( json_obj_get pos_j `line` )
                : ?Json ch_o ( json_obj_get pos_j `character` )
                ?? ln_o {
                    T ln_j → {
                        ?? ch_o {
                            T ch_j → {
                                : ?i line_p ( json_num_as_i ln_j )
                                : ?i col_p ( json_num_as_i ch_j )
                                ?? line_p {
                                    T ln → {
                                        ?? col_p {
                                            T cn → {
                                                : s content ( lsp_get LtDocs uri )
                                                : String prefix ( __prefix_at content ln cn )
                                                : String names ( __all_names )
                                                : ( Slice u ) tsv_v ( string_bytes names )
                                                : i nt . tsv_v len
                                                : ~ i tpos 0
                                                ~ < tpos nt {
                                                    : i tend ( __index_of_byte_v tsv_v tpos nt 9 )
                                                    : i sep ? >= tend 0 tend nt
                                                    : String name ( __substr_v tsv_v tpos sep )
                                                    ? ( __starts_with ( string_data name ) ( string_data prefix ) ) {
                                                        : s defs_val ( lsp_get LtDefs ( string_data name ) )
                                                        ? > ( nurl_str_len defs_val ) 0 {
                                                            : i dn ( nurl_str_len defs_val )
                                                            : i t1 ( __index_of_byte defs_val 0 dn 9 )
                                                            : i t2 ( __index_of_byte defs_val + t1 1 dn 9 )
                                                            ? & >= t1 0 >= t2 0 {
                                                                : String def_uri ( __substr defs_val 0 t1 )
                                                                : String line_s ( __substr defs_val + t1 1 t2 )
                                                                : String kind_s ( __substr defs_val + t2 1 dn )
                                                                : !i ParseErr lr ( string_to_int line_s )
                                                                : !i ParseErr kr ( string_to_int kind_s )
                                                                ?? lr {
                                                                    T def_line → {
                                                                        ?? kr {
                                                                            T def_kind → {
                                                                                : Json it ( __build_completion_item ( string_data name ) ( string_data def_uri ) def_line def_kind )
                                                                                ( json_arr_push items it )
                                                                            }
                                                                            F _ → {}
                                                                        }
                                                                    }
                                                                    F _ → {}
                                                                }
                                                            } {}
                                                        } {}
                                                    } {}
                                                    = tpos ? >= tend 0 + tend 1 nt
                                                }
                                            }
                                            F _ → {}
                                        }
                                    }
                                    F _ → {}
                                }
                            }
                            F _ → {}
                        }
                    }
                    F _ → {}
                }
            }
            F _ → {}
        }
    } {}
    // CompletionList envelope. isIncomplete=false tells the editor
    // the full set is already in `items`, no need to retrigger.
    : Json clist ( json_obj_new )
    ( json_obj_set clist `isIncomplete` ( json_bool F ) )
    ( json_obj_set clist `items` items )
    : Json resp ( __make_response id clist )
    ( write_message resp )
}

// ── Formatting (textDocument/formatting) ─────────────────────────
//
// Pipes the current buffer through the configured formatter's --stdin and
// returns a single TextEdit covering the whole document. The
// `--stdin` mode is the project-canonical entry point — same code
// path as `git diff | nurlfmt --stdin --check` in CI.
//
// LSP TextEdit ranges end at the actual EOF position, in UTF-16 units.

@ __handle_formatting Json id Json params → v {
    : Json edits ( json_arr_new )
    : s uri ( __extract_uri params )
    ? > ( nurl_str_len uri ) 0 {
        : s content ( lsp_get LtDocs uri )
        // Call nurlfmt --stdin; feed the buffer via process_run's
        // stdin_str parameter. nurlfmt: 1 arg = `--stdin`.
        : ( Vec s ) args ( vec_with_cap [s] 1 )
        ( vec_push [s] args `--stdin` )
        : s formatter ( lsp_get LtTools `formatter` )
        : !Output ProcessErr pr ( process_run formatter args content )
        ?? pr {
            F e → {
                : Json failure ( __make_error id -32603 ( nurl_str_cat3 `cannot execute formatter '` formatter ( nurl_str_cat `': ` ( process_err_name e ) ) ) )
                ( write_message failure )
                ^
            }
            T out → {
                ? ( output_success out ) {
                    : s formatted ( output_stdout out )
                    // Replace through EOF, including a final line with
                    // no newline and any non-BMP Unicode characters.
                    : Json range ( json_obj_new )
                    ( json_obj_set range `start` ( __build_position 0 0 ) )
                    ( json_obj_set range `end` ( __position_at_byte content ( nurl_str_len content ) ) )
                    : Json edit ( json_obj_new )
                    ( json_obj_set edit `range` range )
                    ( json_obj_set edit `newText` ( json_str_lit formatted ) )
                    ( json_arr_push edits edit )
                } {
                    : Json failure ( __make_error id -32603 ( nurl_str_cat `formatter failed: ` ( output_stderr out ) ) )
                    ( write_message failure )
                    ^
                }
            }
        }
    } {}
    : Json resp ( __make_response id edits )
    ( write_message resp )
}

// ── Workspace symbol search (workspace/symbol) ───────────────────
//
// `Ctrl+T` in VS Code / `Cmd+T` on macOS: fuzzy-search across every
// known top-level symbol in the workspace + transitive imports.
// Empty query returns the full set so the user can browse; non-empty
// queries filter by case-insensitive substring match.

@ __byte_lower i c → i {
    ? & >= c 65 <= c 90 { ^ + c 32 } {}
    ^ c
}

// Case-insensitive substring search. Empty `needle` matches anything.
@ __ci_contains s hay s needle → b {
    : ( Slice u ) needle_v ( slice_of_str needle )
    : ( Slice u ) hay_v ( slice_of_str hay )
    : i nn ( nurl_str_len needle )
    ? == nn 0 { ^ T } {}
    : i nh ( nurl_str_len hay )
    ? > nn nh { ^ F } {}
    : i limit + - nh nn 1
    : ~ i i 0
    ~ < i limit {
        : ~ b match T
        : ~ i j 0
        ~ & match < j nn {
            : i hc ( __byte_lower ( slice_byte hay_v + i j ) )
            : i nc ( __byte_lower ( slice_byte needle_v j ) )
            ? != hc nc { = match F } {}
            = j + j 1
        }
        ? match { ^ T } {}
        = i + i 1
    }
    ^ F
}

@ __handle_workspace_symbol Json id Json params → v {
    : Json items ( json_arr_new )
    // Extract `query` (a JSON string). Spec says it's always present.
    : ?Json q_o ( json_obj_get params `query` )
    : ~ s query ``
    ?? q_o {
        T qj → = query ( json_str_data qj )
        F _ → {}
    }
    : String names ( __all_names )
    : ( Slice u ) tsv_v ( string_bytes names )
    : i nt . tsv_v len
    : ~ i tpos 0
    ~ < tpos nt {
        : i tend ( __index_of_byte_v tsv_v tpos nt 9 )
        : i sep ? >= tend 0 tend nt
        : String name ( __substr_v tsv_v tpos sep )
        ? ( __ci_contains ( string_data name ) query ) {
            : s defs_val ( lsp_get LtDefs ( string_data name ) )
            ? > ( nurl_str_len defs_val ) 0 {
                : i dn ( nurl_str_len defs_val )
                : i t1 ( __index_of_byte defs_val 0 dn 9 )
                : i t2 ( __index_of_byte defs_val + t1 1 dn 9 )
                ? & >= t1 0 >= t2 0 {
                    : String def_uri ( __substr defs_val 0 t1 )
                    : String line_s ( __substr defs_val + t1 1 t2 )
                    : String kind_s ( __substr defs_val + t2 1 dn )
                    : !i ParseErr lr ( string_to_int line_s )
                    : !i ParseErr kr ( string_to_int kind_s )
                    ?? lr {
                        T def_line → {
                            ?? kr {
                                T def_kind → {
                                    : Json sym ( __build_symbol_information ( string_data name ) ( string_data def_uri ) def_line def_kind )
                                    ( json_arr_push items sym )
                                }
                                F _ → {}
                            }
                        }
                        F _ → {}
                    }
                } {}
            } {}
        } {}
        = tpos ? >= tend 0 + tend 1 nt
    }
    : Json resp ( __make_response id items )
    ( write_message resp )
}

// ── Folding ranges (textDocument/foldingRange) ───────────────────
//
// Char-by-char walker that pairs `{ … }` blocks and emits a
// FoldingRange per multi-line pair. Comments (`//`) and backtick
// strings are skipped so braces inside them don't confuse the
// matcher. Stack of open-line numbers kept in a Vec[i] — vec_push
// on `{`, vec_pop on `}`. Single-line blocks (`{ a b }` on one row)
// are filtered out so the editor doesn't list useless one-row folds.
//
// LSP FoldingRange semantics: startLine + endLine are inclusive,
// both fold-targets. We emit endLine = (close-row - 1) so the
// closing `}` stays visible after the fold collapses.

@ __handle_folding_range Json id Json params → v {
    : Json ranges ( json_arr_new )
    : s uri ( __extract_uri params )
    ? > ( nurl_str_len uri ) 0 {
        : s content ( lsp_get LtDocs uri )
        : ( Slice u ) content_v ( slice_of_str content )
        : i n ( nurl_str_len content )
        : ( Vec i ) stack ( vec_new [i] )
        : ~ i pos 0
        : ~ i line 0
        : ~ i in_string 0
        : ~ i in_comment 0
        ~ < pos n {
            : i c ( slice_byte content_v pos )
            ? != in_string 0 {
                ? == c 96 { = in_string 0 } {}
                ? == c 10 { = line + line 1 } {}
                = pos + pos 1
            } {
                ? != in_comment 0 {
                    ? == c 10 { = in_comment 0 = line + line 1 } {}
                    = pos + pos 1
                } {
                    ? == c 96 { = in_string 1 = pos + pos 1 } {
                        ? & == c 47 & < + pos 1 n == ( slice_byte content_v + pos 1 ) 47 {
                            = in_comment 1
                            = pos + pos 2
                        } {
                            ? == c 123 {
                                ( vec_push [i] stack line )
                                = pos + pos 1
                            } {
                                ? == c 125 {
                                    : ?i op ( vec_pop [i] stack )
                                    ?? op {
                                        T open_line → {
                                            ? > line open_line {
                                                : Json r ( json_obj_new )
                                                ( json_obj_set r `startLine` ( json_int open_line ) )
                                                ( json_obj_set r `endLine` ( json_int - line 1 ) )
                                                ( json_arr_push ranges r )
                                            } {}
                                        }
                                        F _ → {}
                                    }
                                    = pos + pos 1
                                } {
                                    ? == c 10 { = line + line 1 } {}
                                    = pos + pos 1
                                }
                            }
                        }
                    }
                }
            }
        }
    } {}
    : Json resp ( __make_response id ranges )
    ( write_message resp )
}

// ── References (textDocument/references) ────────────────────────────
//
// Sweeps every OPEN document (g_doc_uris) for whole-word identifier
// matches of the symbol under the cursor and returns them as LSP
// Locations. Limited to open buffers — files indexed only for go-to-
// definition are not re-read here — which covers the common
// multi-file editing session. `context.includeDeclaration` is ignored:
// the declaration token is itself an identifier occurrence, so it is
// always included.

// Compare content[st .. st+len) to `name` byte-for-byte (no alloc).
// Both are views the caller measured once: this runs per identifier of a
// document, so measuring either here would make a scan quadratic.
@ __slice_eq ( Slice u ) content_v i st i len ( Slice u ) name_v → b {
    ? != len ( slice_len [u] name_v ) { ^ F } {}
    : ~ i k 0
    : ~ b eq T
    ~ & < k len eq {
        ? != ( slice_byte content_v + st k ) ( slice_byte name_v k ) { = eq F } {}
        = k + k 1
    }
    ^ eq
}

// Append a Location for every whole-word occurrence of `name` in one
// document's content, skipping strings + comments. Positions are
// emitted 0-based (LSP coordinates) directly.
@ __collect_refs_in_doc s uri s content s name Json out → v {
    : ( Slice u ) content_v ( slice_of_str content )
    : ( Slice u ) name_v ( slice_of_str name )
    : i n ( nurl_str_len content )
    : ~ i pos 0
    : ~ i line 0
    : ~ i line_start 0
    : ~ i in_str 0
    : ~ i in_com 0
    ~ < pos n {
        : i c ( slice_byte content_v pos )
        ? == c 10 { = line + line 1 = pos + pos 1 = line_start pos = in_com 0 } {
            ? != in_str 0 {
                ? == c 96 { = in_str 0 } {}
                = pos + pos 1
            } {
                ? != in_com 0 { = pos + pos 1 } {
                    ? == c 96 { = in_str 1 = pos + pos 1 } {
                        ? & & == c 47 < + pos 1 n == ( slice_byte content_v + pos 1 ) 47 {
                            = in_com 1 = pos + pos 2
                        } {
                            ? ( __is_ident_start c ) {
                                : i st pos
                                ~ & < pos n ( __is_ident_byte ( slice_byte content_v pos ) ) { = pos + pos 1 }
                                : i len - pos st
                                ? ( __slice_eq content_v st len name_v ) {
                                    : i scol - st line_start
                                    : Json range ( json_obj_new )
                                    ( json_obj_set range `start` ( __build_position line scol ) )
                                    ( json_obj_set range `end` ( __build_position line + scol len ) )
                                    : Json loc ( json_obj_new )
                                    ( json_obj_set loc `uri` ( json_str_lit uri ) )
                                    ( json_obj_set loc `range` range )
                                    ( json_arr_push out loc )
                                } {}
                            } {
                                = pos + pos 1
                            }
                        }
                    }
                }
            }
        }
    }
}

// Sweep every open document for references to `name`, appending to `out`.
@ __refs_all_docs s name Json out → v {
    : s list ( lsp_get LtDocUris `list` )
    : ( Slice u ) list_v ( slice_of_str list )
    : i n . list_v len
    : ~ i pos 0
    ~ < pos n {
        : i nl ( __index_of_byte_v list_v pos n 10 )
        : i end ? < nl 0 n nl
        : String duri ( __substr_v list_v pos end )
        : s dc ( lsp_get LtDocs ( string_data duri ) )
        ? > ( nurl_str_len dc ) 0 { ( __collect_refs_in_doc ( string_data duri ) dc name out ) } {}
        = pos ? < nl 0 n + nl 1
    }
}

@ __handle_references Json id Json params → v {
    : s uri ( __extract_uri params )
    : Json result ( json_arr_new )
    ? > ( nurl_str_len uri ) 0 {
        : ?Json pos_o ( json_obj_get params `position` )
        ?? pos_o {
            T pos_j → {
                : ?Json ln_o ( json_obj_get pos_j `line` )
                : ?Json ch_o ( json_obj_get pos_j `character` )
                ?? ln_o {
                    T ln_j → {
                        ?? ch_o {
                            T ch_j → {
                                : ?i line_p ( json_num_as_i ln_j )
                                : ?i col_p ( json_num_as_i ch_j )
                                ?? line_p {
                                    T ln → {
                                        ?? col_p {
                                            T cn → {
                                                : s content ( lsp_get LtDocs uri )
                                                ? > ( nurl_str_len content ) 0 {
                                                    : ?String tk ( __token_at content ln cn )
                                                    ?? tk {
                                                        T name → {
                                                            ( __refs_all_docs ( string_data name ) result )
                                                        }
                                                        F _ → {}
                                                    }
                                                } {}
                                            }
                                            F _ → {}
                                        }
                                    }
                                    F _ → {}
                                }
                            }
                            F _ → {}
                        }
                    }
                    F _ → {}
                }
            }
            F _ → {}
        }
    } {}
    : Json resp ( __make_response id result )
    ( write_message resp )
}

// ── Rename (textDocument/rename) ────────────────────────────────────
//
// Rename = references + the declaration site, mapped to TextEdits.
// Reuses the references scanner (__collect_refs_in_doc): every
// Location it produces has its range cloned into a TextEdit
// {range, newText}. The sweep covers the same scope as
// textDocument/references (every open document); additionally, when
// g_defs knows the declaring file and that file is NOT an open
// buffer, it is read from disk and swept too, so the declaration is
// always part of the WorkspaceEdit.
//
// Invalid targets are rejected with JSON-RPC error -32602:
//   * position not on an identifier (whitespace / punctuation /
//     numeric literal),
//   * identifier under the cursor is a reserved word,
//   * newName not shaped [A-Za-z_][A-Za-z0-9_]*,
//   * newName collides with a reserved word.

// Is `name` lexically a valid NURL identifier?
@ __valid_ident s name → b {
    : ( Slice u ) name_v ( slice_of_str name )
    : i n ( nurl_str_len name )
    ? == n 0 { ^ F } {}
    ? ! ( __is_ident_start ( slice_byte name_v 0 ) ) { ^ F } {}
    : ~ i k 1
    ~ < k n {
        ? ! ( __is_ident_byte ( slice_byte name_v k ) ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

// Reserved words rename must never produce or target: the
// single-token type keywords plus named types and the literal /
// decl keywords the lexer treats specially.
@ __is_reserved_word s name → b {
    ? ( __is_type_kw name ) { ^ T } {}
    ? != 0 ( nurl_str_eq name `String` ) { ^ T } {}
    ? != 0 ( nurl_str_eq name `Vec` ) { ^ T } {}
    ? != 0 ( nurl_str_eq name `T` ) { ^ T } {}
    ? != 0 ( nurl_str_eq name `F` ) { ^ T } {}
    ? != 0 ( nurl_str_eq name `pub` ) { ^ T } {}
    ? != 0 ( nurl_str_eq name `simd` ) { ^ T } {}
    ? != 0 ( nurl_str_eq name `inline` ) { ^ T } {}
    ? != 0 ( nurl_str_eq name `unsafe` ) { ^ T } {}
    ^ F
}

// Run the references scanner over one document and clone every
// Location's range into a TextEdit under `changes[uri]`. No-op when
// the doc has no matches (no empty arrays in the WorkspaceEdit).
@ __rename_edits_for_doc s uri s content s name s new_name Json changes → v {
    : Json locs ( json_arr_new )
    ( __collect_refs_in_doc uri content name locs )
    : i nl ( json_arr_len locs )
    ? > nl 0 {
        : Json edits ( json_arr_new )
        : ~ i k 0
        ~ < k nl {
            : ?Json lo ( json_arr_get locs k )
            ?? lo {
                T loc → {
                    : ?Json ro ( json_obj_get loc `range` )
                    ?? ro {
                        T range_j → {
                            : Json edit ( json_obj_new )
                            ( json_obj_set edit `range` ( json_clone range_j ) )
                            ( json_obj_set edit `newText` ( json_str_lit new_name ) )
                            ( json_arr_push edits edit )
                        }
                        F _ → {}
                    }
                }
                F _ → {}
            }
            = k + k 1
        }
        ( json_obj_set changes uri edits )
    } {}
}

// Sweep the same scope as textDocument/references (every open doc),
// then the g_defs declaration file when it isn't an open buffer —
// closed / never-opened decl files are read from disk so the
// declaration site is always covered.
@ __rename_all_docs s name s new_name Json changes → v {
    : s list ( lsp_get LtDocUris `list` )
    : ( Slice u ) list_v ( slice_of_str list )
    : i n . list_v len
    : ~ i pos 0
    ~ < pos n {
        : i nl ( __index_of_byte_v list_v pos n 10 )
        : i end ? < nl 0 n nl
        : String duri ( __substr_v list_v pos end )
        : s dc ( lsp_get LtDocs ( string_data duri ) )
        ? > ( nurl_str_len dc ) 0 { ( __rename_edits_for_doc ( string_data duri ) dc name new_name changes ) } {}
        = pos ? < nl 0 n + nl 1
    }
    : s defs_val ( lsp_get LtDefs name )
    ? > ( nurl_str_len defs_val ) 0 {
        : i dn ( nurl_str_len defs_val )
        : i t1 ( __index_of_byte defs_val 0 dn 9 )
        ? >= t1 0 {
            : String def_uri ( __substr defs_val 0 t1 )
            : s open_body ( lsp_get LtDocs ( string_data def_uri ) )
            ? == 0 ( nurl_str_len open_body ) {
                : String def_path ( __uri_to_path ( string_data def_uri ) )
                : s def_content ( __read_if_exists ( string_data def_path ) )
                ? > ( nurl_str_len def_content ) 0 {
                    ( __rename_edits_for_doc ( string_data def_uri ) def_content name new_name changes )
                } {}
            } {}
        } {}
    } {}
}

@ __handle_rename Json id Json params → v {
    : s uri ( __extract_uri params )
    : ~ s new_name ``
    : ?Json nn_o ( json_obj_get params `newName` )
    ?? nn_o {
        T nj → = new_name ( json_str_data nj )
        F _ → {}
    }
    // Position extraction (same envelope walk as references).
    : ~ i p_line 0
    : ~ i p_col 0
    : ~ b have_pos F
    : ?Json pos_o ( json_obj_get params `position` )
    ?? pos_o {
        T pos_j → {
            : ?Json ln_o ( json_obj_get pos_j `line` )
            : ?Json ch_o ( json_obj_get pos_j `character` )
            ?? ln_o {
                T ln_j → {
                    ?? ch_o {
                        T ch_j → {
                            : ?i line_p ( json_num_as_i ln_j )
                            : ?i col_p ( json_num_as_i ch_j )
                            ?? line_p {
                                T ln → {
                                    ?? col_p {
                                        T cn → { = p_line ln = p_col cn = have_pos T }
                                        F _ → {}
                                    }
                                }
                                F _ → {}
                            }
                        }
                        F _ → {}
                    }
                }
                F _ → {}
            }
        }
        F _ → {}
    }

    : ~ s err_msg ``
    : ~ b have_err F
    : Json changes ( json_obj_new )
    ? ! ( __valid_ident new_name ) {
        = err_msg `rename rejected: newName is not a valid NURL identifier ([A-Za-z_][A-Za-z0-9_]*)`
        = have_err T
    } {
        ? ( __is_reserved_word new_name ) {
            = err_msg `rename rejected: newName collides with a NURL type keyword or reserved word`
            = have_err T
        } {
            : s content ( lsp_get LtDocs uri )
            ? | ! have_pos == ( nurl_str_len content ) 0 {
                = err_msg `rename rejected: document not open or position missing`
                = have_err T
            } {
                : ?String tk ( __token_at content p_line p_col )
                ?? tk {
                    F _ → {
                        = err_msg `rename rejected: no identifier at the given position (keyword, literal, or whitespace)`
                        = have_err T
                    }
                    T name → {
                        ? ! ( __is_ident_start ( string_get name 0 ) ) {
                            = err_msg `rename rejected: position is on a numeric literal, not an identifier`
                            = have_err T
                        } {
                            ? ( __is_reserved_word ( string_data name ) ) {
                                = err_msg `rename rejected: cannot rename a NURL type keyword or reserved word`
                                = have_err T
                            } {
                                ( __rename_all_docs ( string_data name ) new_name changes )
                            }
                        }
                    }
                }
            }
        }
    }
    ? have_err {
        : Json resp ( __make_error id - 0 32602 err_msg )
        ( write_message resp )
    } {
        : Json we ( json_obj_new )
        ( json_obj_set we `changes` changes )
        : Json resp ( __make_response id we )
        ( write_message resp )
    }
}

// ── Open-document roster (for the references sweep) ─────────────────

// True when `uri` already appears as a full line in the newline-
// separated roster.
@ __uri_in_list s list s uri → b {
    : ( Slice u ) list_v ( slice_of_str list )
    : ( Slice u ) uri_v ( slice_of_str uri )
    : i n ( slice_len [u] list_v )
    : ~ i pos 0
    : ~ b found F
    ~ & < pos n ! found {
        : i nl ( __index_of_byte_v list_v pos n 10 )
        : i end ? < nl 0 n nl
        ? ( __slice_eq list_v pos - end pos uri_v ) { = found T } {}
        = pos ? < nl 0 n + nl 1
    }
    ^ found
}

@ __track_doc_uri s uri → v {
    : s cur ( lsp_get LtDocUris `list` )
    ? ( __uri_in_list cur uri ) {} {
        : String acc ( string_with_cap + + ( nurl_str_len cur ) ( nurl_str_len uri ) 1 )
        ? > ( nurl_str_len cur ) 0 { ( string_push_str acc cur ) ( string_push_char acc 10 ) } {}
        ( string_push_str acc uri )
        ( lsp_def LtDocUris `list` ( string_data acc ) )
    }
}

// ── Request / notification dispatch ────────────────────────────────

@ __handle_initialize Json id Json params → v {
    ( __configure_tools params )
    // Capture rootUri / rootPath if the client sent one. Either field
    // is enough; rootUri is the modern form, rootPath is deprecated
    // but still seen from older clients.
    : ?Json ru ( json_obj_get params `rootUri` )
    ?? ru {
        T uj → {
            : String p ( __uri_to_path ( json_str_data uj ) )
            // Strip a trailing slash if present so resolve_import_path
            // can simply append `/<rel>`.
            : i ln ( string_len p )
            ? & > ln 0 == ( string_get p - ln 1 ) 47 {
                : String p2 ( __substr ( string_data p ) 0 - ln 1 )
                ( __set_workspace_root ( string_data p2 ) )
            } {
                ( __set_workspace_root ( string_data p ) )
            }
        }
        F _ → {
            : ?Json rp ( json_obj_get params `rootPath` )
            ?? rp {
                T sj → ( __set_workspace_root ( json_str_data sj ) )
                F _ → {}
            }
        }
    }

    // A workspace may differ from the server's launch directory. This is
    // also the CLI context for project-root imports such as deps/<name>.
    ? != 0 g_workspace_root_set {
        : s root ( __get_workspace_root )
        ?? ( env_chdir root ) {
            T → {}
            F _ → { ( lsp_def LtTools `workspace_error` ( nurl_str_cat `cannot enter workspace directory: ` root ) ) }
        }
    } {}
    : Json caps ( __build_capabilities )
    : Json info ( __build_server_info )
    : Json result ( json_obj_new )
    ( json_obj_set result `capabilities` caps )
    ( json_obj_set result `serverInfo` info )
    : Json resp ( __make_response id result )
    ( write_message resp )
}

@ __handle_shutdown Json id → v {
    = g_shutdown_received T
    : Json resp ( __make_response id ( json_null ) )
    ( write_message resp )
}

@ __handle_unknown_request Json id s method → v {
    : String msg ( string_with_cap 64 )
    ( string_push_str msg `method not found: ` )
    ( string_push_str msg method )
    : Json resp ( __make_error id - 0 32601 ( string_data msg ) )
    ( write_message resp )
}

@ __dispatch Json msg → v {
    : ?Json mo ( json_obj_get msg `method` )
    ?? mo {
        F _ → {}
        T method_j → {
            : s method ( json_str_data method_j )
            : ?Json id_o ( json_obj_get msg `id` )
            ?? id_o {
                T id_j → {
                    : Json id ( json_clone id_j )
                    ? ( nurl_str_eq method `initialize` ) {
                        : ?Json params_o ( json_obj_get msg `params` )
                        ?? params_o {
                            T params_j → ( __handle_initialize id params_j )
                            F _ → ( __handle_initialize id ( json_obj_new ) )
                        }
                    } {
                        ? ( nurl_str_eq method `shutdown` ) {
                            ( __handle_shutdown id )
                        } {
                            ? ( nurl_str_eq method `textDocument/definition` ) {
                                : ?Json params_o ( json_obj_get msg `params` )
                                ?? params_o {
                                    T params_j → ( __handle_definition id params_j )
                                    F _ → {
                                        : Json resp ( __make_response id ( json_null ) )
                                        ( write_message resp )
                                    }
                                }
                            } {
                                ? ( nurl_str_eq method `textDocument/documentSymbol` ) {
                                    : ?Json params_o ( json_obj_get msg `params` )
                                    ?? params_o {
                                        T params_j → ( __handle_document_symbol id params_j )
                                        F _ → {
                                            : Json resp ( __make_response id ( json_arr_new ) )
                                            ( write_message resp )
                                        }
                                    }
                                } {
                                    ? ( nurl_str_eq method `textDocument/hover` ) {
                                        : ?Json params_o ( json_obj_get msg `params` )
                                        ?? params_o {
                                            T params_j → ( __handle_hover id params_j )
                                            F _ → {
                                                : Json resp ( __make_response id ( json_null ) )
                                                ( write_message resp )
                                            }
                                        }
                                    } {
                                        ? ( nurl_str_eq method `textDocument/completion` ) {
                                            : ?Json params_o ( json_obj_get msg `params` )
                                            ?? params_o {
                                                T params_j → ( __handle_completion id params_j )
                                                F _ → {
                                                    : Json resp ( __make_response id ( json_arr_new ) )
                                                    ( write_message resp )
                                                }
                                            }
                                        } {
                                            ? ( nurl_str_eq method `textDocument/formatting` ) {
                                                : ?Json params_o ( json_obj_get msg `params` )
                                                ?? params_o {
                                                    T params_j → ( __handle_formatting id params_j )
                                                    F _ → {
                                                        : Json resp ( __make_response id ( json_arr_new ) )
                                                        ( write_message resp )
                                                    }
                                                }
                                            } {
                                                ? ( nurl_str_eq method `workspace/symbol` ) {
                                                    : ?Json params_o ( json_obj_get msg `params` )
                                                    ?? params_o {
                                                        T params_j → ( __handle_workspace_symbol id params_j )
                                                        F _ → {
                                                            : Json resp ( __make_response id ( json_arr_new ) )
                                                            ( write_message resp )
                                                        }
                                                    }
                                                } {
                                                    ? ( nurl_str_eq method `textDocument/foldingRange` ) {
                                                        : ?Json params_o ( json_obj_get msg `params` )
                                                        ?? params_o {
                                                            T params_j → ( __handle_folding_range id params_j )
                                                            F _ → {
                                                                : Json resp ( __make_response id ( json_arr_new ) )
                                                                ( write_message resp )
                                                            }
                                                        }
                                                    } {
                                                        ? ( nurl_str_eq method `textDocument/references` ) {
                                                            : ?Json params_o ( json_obj_get msg `params` )
                                                            ?? params_o {
                                                                T params_j → ( __handle_references id params_j )
                                                                F _ → {
                                                                    : Json resp ( __make_response id ( json_arr_new ) )
                                                                    ( write_message resp )
                                                                }
                                                            }
                                                        } {
                                                            ? ( nurl_str_eq method `textDocument/rename` ) {
                                                                : ?Json params_o ( json_obj_get msg `params` )
                                                                ?? params_o {
                                                                    T params_j → ( __handle_rename id params_j )
                                                                    F _ → {
                                                                        : Json resp ( __make_error id - 0 32602 `rename rejected: missing params` )
                                                                        ( write_message resp )
                                                                    }
                                                                }
                                                            } {
                                                                ( __handle_unknown_request id method )
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                F _ → {
                    // Notification — no response required.
                    ? ( nurl_str_eq method `exit` ) {
                        = g_exit_requested T
                    } {
                        ? ( nurl_str_eq method `initialized` ) {} {
                            : ?Json params_o ( json_obj_get msg `params` )
                            ?? params_o {
                                T params_j → {
                                    ? ( nurl_str_eq method `textDocument/didOpen` ) {
                                        ( __handle_did_open params_j )
                                    } {
                                        ? ( nurl_str_eq method `textDocument/didChange` ) {
                                            ( __handle_did_change params_j )
                                        } {
                                            ? ( nurl_str_eq method `textDocument/didClose` ) {
                                                ( __handle_did_close params_j )
                                            } {
                                                ( nurl_eprintln method )
                                            }
                                        }
                                    }
                                }
                                F _ → ( nurl_eprintln method )
                            }
                        }
                    }
                }
            }
        }
    }
}

@ main → i {
    ( __lsp_tables_init )
    : ~ b done F
    ~ ! done {
        : ?Json mr ( read_message )
        ?? mr {
            F _ → { = done T }
            T msg → {
                ( __dispatch msg )
                ? g_exit_requested { = done T } {}
            }
        }
    }
    ? g_shutdown_received { ^ 0 } { ^ 1 }
}
