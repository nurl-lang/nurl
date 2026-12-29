// util.nu — files, hashes and child processes for nurl-cert.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/hash_sha256.nu`
$ `stdlib/std/process.nu`
$ `stdlib/std/sort.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/std/sysinfo.nu`
$ `stdlib/std/path.nu`

@ nc_join s a s b → String {
    : String out ( string_from a )
    ? ! ( string_ends_with out `/` ) { ( string_push_char out 47 ) } {}
    ( string_push_str out b )
    ^ out
}

// Does this host take a backslash for a path separator (Windows)?
@ nc_backslash_sep → b { ^ == ( sys_os ) SYS_OS_WINDOWS }

@ __nc_sep i c → b { ^ | == c 47 & == c 92 ( nc_backslash_sep ) }

// Is `path` fully qualified, the same file from any working directory:
// `/…`; on Windows instead a drive's `X:/…` or `X:\…` and a share's
// `\\host\…` (elsewhere a backslash is a file name's byte). A Windows
// `\x` or `/x` names x on the working directory's drive: not qualified.
@ nc_is_abs s path → b {
    : i c0 ( nurl_str_get path 0 )
    ? ! ( nc_backslash_sep ) { ^ == c0 47 } {}
    ? & ( __nc_sep c0 ) ( __nc_sep ( nurl_str_get path 1 ) ) { ^ T } {}
    : b letter | & >= c0 65 <= c0 90 & >= c0 97 <= c0 122
    ? & letter == ( nurl_str_get path 1 ) 58 { ^ ( __nc_sep ( nurl_str_get path 2 ) ) } {}
    ^ F
}

@ __nc_upper i c → i { ^ ? & >= c 97 <= c 122 - c 32 c }

// The root of Windows directory `d`: its drive `X:`, or the share
// `\\host\share` it lies under; empty for any other.
@ __nc_root String d → String {
    : i n ( string_len d )
    ? & >= n 2 == ( string_get d 1 ) 58 { ^ ( string_substr d 0 2 ) } {}
    ? | < n 2 | ! ( __nc_sep ( string_get d 0 ) ) ! ( __nc_sep ( string_get d 1 ) ) { ^ ( string_new ) } {}
    // past `\\`, the host, its separator, then the share
    : ~ i k 2
    : ~ i seps 0
    ~ & < k n < seps 2 {
        ? ( __nc_sep ( string_get d k ) ) { = seps + seps 1 } {}
        ? < seps 2 { = k + k 1 } {}
    }
    ^ ( string_substr d 0 k )
}

// `path` made absolute against the working directory (on Windows, a path
// rooted on no drive, `\x`, against the working directory's drive), so a
// later change of directory or drive does not change the file it names.
@ nc_abs s path → String {
    ? ( nc_is_abs path ) { ^ ( string_from path ) } {}
    // (Windows resolves a path that exists itself: a drive-relative
    // `D:rel` against D:'s own current directory, which only the system
    // knows; what follows is for a path not made yet, as a bundle's)
    ? ( nc_backslash_sep ) {
        ?? ( path_canonical @ Path { ( string_from path ) } ) {
            T p → { ^ ( string_from ( path_str p ) ) }
            F → {}
        }
    } {}
    ^ ?? ( env_cwd ) {
        T cwd → {
            // (a drive-relative `X:rel`, on the working directory's drive:
            // under the working directory; on another drive it keeps its
            // drive, and nothing here knows that drive's directory)
            : i p0 ( nurl_str_get path 0 )
            ? & & ( nc_backslash_sep ) == ( nurl_str_get path 1 ) 58 | & >= p0 65 <= p0 90 & >= p0 97 <= p0 122 {
                : String r ( __nc_root cwd )
                ? & == ( string_len r ) 2 == ( __nc_upper ( string_get r 0 ) ) ( __nc_upper p0 ) {
                    : String rest ( string_from path )
                    ^ ( nc_join ( string_data cwd ) ( string_data ( string_substr rest 2 - ( string_len rest ) 2 ) ) )
                } {}
                ^ ( string_from path )
            } {}
            ? ( __nc_sep ( nurl_str_get path 0 ) ) {
                // (the root of the working directory before `\x`: `C:` of
                // `C:\work`, `\\host\share` of `\\host\share\work`)
                : String o ( __nc_root cwd )
                ( string_push_str o path )
                o
            } { ( nc_join ( string_data cwd ) path ) }
        }
        F _ → ( string_from path )
    }
}

// ── Names of source files (AGORA-1032) ───────────────────────────────
//
// A bundle names a source file as nurlc does (its core IR, its records):
// `stdlib/…` for the library, else the path relative to the program's root,
// `/` between its parts. A bundle is made on one machine and read on
// others, so no name in it may depend on the machine, nor hold anyone's
// paths: none is absolute, has a drive or a `\`, or climbs out with `..`.

// Is `name` such a name: relative, its parts separated by `/`, none of
// them empty, `.` or `..`, and no `\` or `:` in it?
@ nc_portable_name s name → b {
    : ( Slice u ) t ( slice_of_str name )
    : i n ( slice_len [u] t )
    ? == n 0 { ^ F } {}
    : ~ i a 0
    ~ <= a n {
        : ~ i z a
        ~ & < z n != ( slice_byte t z ) 47 {
            : i c ( slice_byte t z )
            ? | == c 92 == c 58 { ^ F } {}
            = z + z 1
        }
        : i len - z a
        ? == len 0 { ^ F } {}
        ? & == len 1 == ( slice_byte t a ) 46 { ^ F } {}
        ? & & == len 2 == ( slice_byte t a ) 46 == ( slice_byte t + a 1 ) 46 { ^ F } {}
        = a + z 1
    }
    ^ T
}

// `path` without its `.` parts (`<cwd>/.`, `./main.nu`, `a/./b`): the
// same file, spelled the one way nc_rel_under and nc_portable_name read.
// A `..` part stays (it is not resolved as text: through a symlink it
// climbs elsewhere), and so does a leading root.
@ nc_drop_dots s path → String {
    : ( Slice u ) t ( slice_of_str path )
    : i n ( slice_len [u] t )
    : ~ String o ( string_new )
    : ~ i a 0
    ~ < a n {
        : ~ i z a
        ~ & < z n ! ( __nc_sep ( slice_byte t z ) ) { = z + z 1 }
        : b dot & == - z a 1 == ( slice_byte t a ) 46
        ? ! dot {
            ( string_push_window o t a - z a )
            ? < z n { ( string_push_char o ( slice_byte t z ) ) } {}
        } {}
        = a + z 1
    }
    // (a trailing separator a dropped last part left behind)
    : ~ i m ( string_len o )
    ~ & > m 1 ( __nc_sep ( string_get o - m 1 ) ) {
        = o ( string_substr o 0 - m 1 )
        = m - m 1
    }
    ^ o
}

// `path` (absolute) as a name under `root` (absolute): its parts below
// root, joined by `/`; none when it does not lie under root. On Windows
// either separator counts and letters compare without case, as the file
// system does.
@ nc_rel_under s root s path → ?String {
    : ( Slice u ) r ( slice_of_str root )
    : ( Slice u ) p ( slice_of_str path )
    : ~ i rn ( slice_len [u] r )
    : i pn ( slice_len [u] p )
    : b win ( nc_backslash_sep )
    ~ & > rn 0 ( __nc_sep ( slice_byte r - rn 1 ) ) { = rn - rn 1 }
    ? >= rn pn { ^ @ ?String { F } } {}
    : ~ i k 0
    ~ < k rn {
        : i a ( slice_byte r k )
        : i b ( slice_byte p k )
        : b same ? win | & ( __nc_sep a ) ( __nc_sep b ) == ( __nc_upper a ) ( __nc_upper b ) == a b
        ? ! same { ^ @ ?String { F } } {}
        = k + k 1
    }
    ? ! ( __nc_sep ( slice_byte p rn ) ) { ^ @ ?String { F } } {}
    : String o ( string_new )
    : ~ i j + rn 1
    ~ < j pn {
        : i c ( slice_byte p j )
        ? & win == c 92 { ( string_push_char o 47 ) } { ( string_push_char o c ) }
        = j + j 1
    }
    ^ @ ?String { T o }
}

// The file a source name is read from, the root being the working
// directory: a `stdlib/…` name from the selected standard library's root
// `stdlib` (--stdlib), never from the root (certify refuses a root with a
// `stdlib/` of its own, cert_root_ok); any other name from the root.
@ nc_src_path s stdlib s name → String {
    ? ( string_starts_with ( string_from name ) `stdlib/` ) { ^ ( nc_join stdlib name ) } {}
    ^ ( string_from name )
}

// Are directories `a` and `b` the same directory (their canonical paths, on
// Windows compared as its file system compares names)? F when either
// cannot be resolved.
@ nc_same_dir s a s b → b {
    : String ca ?? ( path_canonical @ Path { ( string_from a ) } ) { T p → ( string_from ( path_str p ) ) F → { ^ F } }
    : String cb ?? ( path_canonical @ Path { ( string_from b ) } ) { T p → ( string_from ( path_str p ) ) F → { ^ F } }
    : ( Slice u ) x ( slice_of_str ( string_data ca ) )
    : ( Slice u ) y ( slice_of_str ( string_data cb ) )
    : ~ i xn ( slice_len [u] x )
    : ~ i yn ( slice_len [u] y )
    ~ & > xn 1 ( __nc_sep ( slice_byte x - xn 1 ) ) { = xn - xn 1 }
    ~ & > yn 1 ( __nc_sep ( slice_byte y - yn 1 ) ) { = yn - yn 1 }
    ? != xn yn { ^ F } {}
    : b win ( nc_backslash_sep )
    : ~ i k 0
    ~ < k xn {
        : i c ( slice_byte x k )
        : i d ( slice_byte y k )
        : b same ? win | & ( __nc_sep c ) ( __nc_sep d ) == ( __nc_upper c ) ( __nc_upper d ) == c d
        ? ! same { ^ F } {}
        = k + k 1
    }
    ^ T
}

// May a program be certified from the working directory, its root, with
// the standard library's root `stdlib`? Not when the root holds a
// `stdlib/` directory that is not the library's own. nurlc resolves
// `stdlib/…` in $NURL_STDLIB only and trusts no other tree (AGORA-1050),
// so such a directory is no longer read as the library. The refusal
// stays as defence in depth: a bundle names library files `stdlib/…`,
// and a root holding a second tree by that name is one a reader could
// confuse with the library. A root whose `stdlib/` is the library's (the
// checkout's own) may.
@ cert_root_ok s stdlib → b {
    : b has ?? ( fs_stat `stdlib` ) { T st → ( stat_is_dir st ) F _ → F }
    ? ! has { ^ T } {}
    ^ ( nc_same_dir `stdlib` ( string_data ( nc_join stdlib `stdlib` ) ) )
}
// The lowercase hex sha256 of a file's bytes, or none when it cannot be
// read.
@ nc_sha256_file s path → ?String {
    ^ ?? ( read_file_bytes path ) {
        T bytes → @ ?String { T ( bytes_to_hex ( sha256_pure bytes ) ) }
        F _ → @ ?String { F }
    }
}

@ nc_sha256_text s text → String {
    ^ ( bytes_to_hex ( sha256_pure ( bytes_from_str text ) ) )
}

@ nc_read s path → ?String {
    ^ ?? ( read_file path ) {
        T text → @ ?String { T text }
        F _ → @ ?String { F }
    }
}

@ nc_write s path s text → b {
    ^ ?? ( write_file path text ) {
        T _ → T
        F _ → F
    }
}

@ nc_mkdirs s path → b {
    ^ ?? ( dir_create_all path ) {
        T _ → T
        F _ → F
    }
}

// A child's run: whether it started, its exit code, and what it wrote.
: Run {
    b started
    i code
    String out
    String err
}

@ nc_run s cmd ( Vec String ) args → Run {
    ^ ( nc_run_stdin cmd args `` )
}

// `nc_run`, the child tied to this process on Windows: it ends, with what
// it starts, when this process does, killed or not (process_run_tied; on
// POSIX the same as nc_run).
@ nc_run_tied s cmd ( Vec String ) args → Run {
    : i n ( vec_len [String] args )
    : ( Vec s ) av ( vec_with_cap [s] n )
    : ~ i k 0
    ~ < k n {
        ?? ( vec_get [String] args k ) { T a → ( vec_push [s] av ( string_data a ) ) F → {} }
        = k + k 1
    }
    ^ ?? ( process_run_tied cmd av `` `` 0 ) {
        T o → {
            : String so ( string_new )
            ( string_push_str so ( output_stdout o ) )
            : String se ( string_new )
            ( string_push_str se ( output_stderr o ) )
            @ Run { T ( output_exit_code o ) so se }
        }
        F e → {
            : String se ( string_from `could not start ` )
            ( string_push_str se ( string_data ( path_basename cmd ) ) )
            ( string_push_str se `: ` )
            ( string_push_str se ( process_err_name e ) )
            @ Run { F -1 ( string_new ) se }
        }
    }
}

@ nc_run_stdin s cmd ( Vec String ) args s stdin_text → Run {
    ^ ?? ( process_run_strings cmd args stdin_text ) {
        T o → {
            : String so ( string_new )
            ( string_push_str so ( output_stdout o ) )
            : String se ( string_new )
            ( string_push_str se ( output_stderr o ) )
            @ Run { T ( output_exit_code o ) so se }
        }
        F e → {
            // (by its file name: the words may end up in a bundle's reason,
            // which names no machine's path, AGORA-1069)
            : String se ( string_from `could not start ` )
            ( string_push_str se ( string_data ( path_basename cmd ) ) )
            ( string_push_str se `: ` )
            ( string_push_str se ( process_err_name e ) )
            @ Run { F -1 ( string_new ) se }
        }
    }
}

@ nc_sort ( Vec String ) v → v {
    ( sort_by [String] v \ String a String b → i { ^ ( nurl_str_cmp ( string_data a ) ( string_data b ) ) } )
}

// Where `what` next stands in `t` from `a` on, or `z` where it does not before it: by the
// C library's search, and not a byte at a time (a module's text is megabytes).
@ nc_next ( Slice u ) t i a i z ( Slice u ) what → i {
    // (in the window alone: a line with none is not to cost the rest of the text)
    : i at ( slice_find_bytes ( slice_window [u] t a - z a ) 0 what )
    ^ ? < at 0 z + a at
}

// Lines of `text`, without their newlines.
@ nc_lines s text → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : ( Slice u ) t ( slice_of_str text )
    : i n ( slice_len [u] t )
    : ~ i a 0
    ~ < a n {
        : i z ( nc_next t a n ( slice_of_str `\n` ) )
        : String l ( string_new )
        ( string_push_window l t a - z a )
        ( vec_push [String] out l )
        = a + z 1
    }
    ^ out
}

@ nc_is String a s b → b { ^ != 0 ( nurl_str_eq ( string_data a ) b ) }

@ nc_eprint2 s a s b → v {
    ( nurl_eprint a )
    ( nurl_eprintln b )
}

// (AGORA-1644) Is the term of Program.lean `text` one whose `main` is an open
// stub (tolean.nu's `__fn_stub`): functions of the program have no place in it?
// (Read as Lean reads it, whatever spaces, line ends and parentheses stand
// between its tokens, which shape.nu's grammar allows.)
@ cert_open String text → b {
    : ( Slice u ) t ( string_bytes text )
    : i n ( slice_len [u] t )
    : ~ i a 0
    ~ < a n {
        ? & == ( slice_byte t a ) 98 ( __nc_open_at t a ) { ^ T } {}
        = a + a 1
    }
    ^ F
}

@ __nc_open_at ( Slice u ) t i a → b {
    : ( Slice u ) w ( slice_of_str `body:=.seq.panic.panic` )
    : i nw ( slice_len [u] w )
    : i n ( slice_len [u] t )
    : ~ i k a
    : ~ i j 0
    ~ & < k n < j nw {
        : i c ( slice_byte t k )
        ? | | | == c 32 == c 10 == c 40 == c 41 {} {
            ? != c ( slice_byte w j ) { ^ F } {}
            = j + j 1
        }
        = k + k 1
    }
    ^ == j nw
}
