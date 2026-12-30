// voice.nu: speech from the Kokoro-82M model, on the CPU, in NURL alone.
//
//   voice <model.onnx> <voice.bin> <script.txt> <outdir>
//
// A line of the script is one utterance:
//   name <TAB> speed <TAB> token ids, space-separated, with the 0 at both ends
// It becomes <outdir>/<name>.wav (24 kHz, mono, 32-bit float) and
// <outdir>/<name>.dur (the frames each token lasts, one per line; a frame is
// 600 samples).
//
// Environment: VOICE_THREADS (3), VOICE_PROFILE=1 (time by operation),
// VOICE_CLEAN_PHASE=1 (see stft.nu),
// VOICE_DUMP=<dir> (every node's outputs, raw). VOICE_REF=<dir> holds another
// program's outputs in the same form: VOICE_FORCE=<k> puts its values in
// place of node k's, VOICE_FORCE=all measures every node against them and
// then hands its successors the other program's values, so that each node is
// judged by its own error alone.

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/mmap.nu`
$ `run.nu`

: i RATE 24000
: i FRAME 600
: i STYLE 256

@ say s text → v { ( nurl_eprint text ) }

@ say_f f x → v { ( nurl_eprint ( nurl_str_float x ) ) }

// ── files ────────────────────────────────────────────────────────────

// SAFETY: the caller has `n` bytes at `p`; the FILE is opened and closed here.
raw @ write_bytes_to s path * u p i n → v {
    : s fp ( fopen path `wb` )
    ? == # i fp 0 { ( nurl_eprintln path ) ( die `this file cannot be written` ) } {}
    ? > n 0 { ( need == ( fwrite # s p 1 n fp ) n `the disk took less than was written` ) } {}
    : i32 _c ( fclose fp )
}

// SAFETY: the caller has two bytes at p + at.
raw @ put16 * u p i at i x → v {
    = . p at # u & x 255
    = . p + at 1 # u & >> x 8 255
}

// SAFETY: the caller has four bytes at p + at.
raw @ put32 * u p i at i x → v {
    ( put16 p at & x 65535 )
    ( put16 p + at 2 & >> x 16 65535 )
}

// SAFETY: the caller has `n` elements at `x`. The header fills bytes 0 to 43 of
// a block 44 longer than the samples, which is let go here.
raw @ write_wav s path * f32 x i n → v {
    : i data * 4 ( times n 1 )
    : *u p # *u ( nurl_alloc + 44 data )
    ( copy_bytes p # *u `RIFF` 4 )
    ( put32 p 4 + 36 data )
    ( copy_bytes ( uat p 8 ) # *u `WAVEfmt ` 8 )
    ( put32 p 16 16 )
    ( put16 p 20 3 )  // samples are floats
    ( put16 p 22 1 )
    ( put32 p 24 RATE )
    ( put32 p 28 * 4 RATE )
    ( put16 p 32 4 )
    ( put16 p 34 32 )
    ( copy_bytes ( uat p 36 ) # *u `data` 4 )
    ( put32 p 40 data )
    ( copy_bytes ( uat p 44 ) # *u x data )
    ( write_bytes_to path p + 44 data )
    ( nurl_free # s p )
}

@ path_of s dir s name s ending → String {
    : String p ( string_from dir )
    ( string_push_str p `/` )
    ( string_push_str p name )
    ( string_push_str p ending )
    ^ p
}

// SAFETY: `d` is a live tensor; the bytes written are `text`'s, which lives to
// the end of the function.
raw @ write_durations s path * Ten d → v {
    // The model gives them unrounded; it speaks the nearest whole number of
    // frames, at least one.
    : String text ( string_new )
    : ~ i k 0
    ~ < k . d n {
        : f v ( m_round ( num_at d k ) )
        ( string_push_int text ? < v 1.0 1 ( m_int v ) )
        ( string_push_str text `\n` )
        = k + k 1
    }
    ( write_bytes_to path # *u ( string_data text ) ( string_len text ) )
}

// ── the script ───────────────────────────────────────────────────────

// `name` and `ids` are the reader's to release.
raw : Line { s name f speed * Ten ids }

// A number: digits, at least one, with an optional point. Moves `at` past it.
// SAFETY: the caller has `end` bytes at `p` and 0 <= at; each is read behind
// `at` < `end`.
raw @ parse_number * u p inout i at i end → f {
    : ~ f v 0.0
    : ~ f unit 1.0
    : ~ b point F
    : ~ b digits F
    ~ < at end {
        : i c # i . p at
        ? & >= c 48 <= c 57 {
            = digits T
            ? point { = unit / unit 10.0 = v + v * unit # f - c 48 } { = v + * v 10.0 # f - c 48 }
        } ? & == c 46 ! point { = point T } { break }
        = at + at 1
    }
    ( need digits `a number was expected in the script` )
    ^ v
}

// SAFETY: the caller has `end` bytes at `p` and 0 <= from; every read is behind
// `at` < `end`. `ids` has a place for each byte that is left, and a token takes
// at least one. The caller releases the name and the tensor.
raw @ parse_line * u p i from i end → Line {
    : ~ i at from
    ~ & < at end != # i . p at 9 { = at + at 1 }
    ( need < at end `a script line without a tab` )
    : s name ( nurl_strdup_n # s ( uat p from ) - at from )
    = at + at 1
    : f speed ( parse_number p at end )
    ( need & < at end == # i . p at 9 `a script line without a second tab` )
    = at + at 1
    : *Ten ids ( ten_head I64 2 )
    : *i d . ids d
    = . d 0 1
    = . d 1 - end at
    ( ten_room ids )
    : *i out ( ti ids )
    : ~ i n 0
    ~ < at end {
        ? | == # i . p at 32 == # i . p at 13 { = at + at 1 } {
            = . out n ( m_trunc ( parse_number p at end ) )
            = n + n 1
        }
    }
    ( need > n 2 `a script line without tokens` )
    = . d 1 n
    = . ids n n
    ^ @ Line { name speed ids }
}

@ whole_file s path → MappedFile {
    ?? ( file_map path ) {
        T m → ^ m
        F _ → { ( nurl_eprintln path ) ( die `this file cannot be read` ) }
    }
    ^ ( mapped_of_bytes ( vec_new [u] ) )
}

// ── one utterance ────────────────────────────────────────────────────

@ node_file s dir i k i j → String {
    : String p ( string_from dir )
    ( string_push_str p `/` )
    ( string_push_int p k )
    ( string_push_str p `_` )
    ( string_push_int p j )
    ( string_push_str p `.bin` )
    ^ p
}

// SAFETY: `res` is run_graph's array: 0, or the address of a live tensor, which
// has `n` elements of its type at `p`.
raw @ dump_node s dir i k * Node n * i res → v {
    : ~ i j 0
    ~ < j . n nout {
        ? != . res j 0 {
            : *Ten t # *Ten . res j
            ( write_bytes_to ( string_data ( node_file dir k j ) ) . t p * . t n ( dt_size . t dt ) )
        } {}
        = j + j 1
    }
}

// Signal and error energy of each output against the reference, on a line of
// its own: node, output, kind, energy, error energy, largest error.
// SAFETY: as dump_node. The file is as long as the tensor's elements before it
// is copied over them, and stays mapped to the end of the round.
raw @ force_node s dir b tell i k * Node n * i res → v {
    : ~ i j 0
    ~ < j . n nout {
        ? != . res j 0 {
            : *Ten t # *Ten . res j
            : MappedFile m ( whole_file ( string_data ( node_file dir k j ) ) )
            ( need == ( mapped_len m ) * . t n ( dt_size . t dt ) `a reference of another size` )
            ? tell {
                : *Ten r ( ten_like t . t dt )
                ( copy_bytes . r p ( mapped_ptr m ) ( mapped_len m ) )
                : ~ f all 0.0
                : ~ f off 0.0
                : ~ f most 0.0
                : ~ i q 0
                ~ < q . t n {
                    : f x ( num_at r q )
                    : f e - ( num_at t q ) x
                    : f a ? < e 0.0 - 0.0 e e
                    = all + all * x x
                    = off + off * e e
                    ? > a most { = most a } {}
                    = q + q 1
                }
                ( ten_drop r )
                ( nurl_print_int k )
                ( nurl_print ` ` )
                ( nurl_print_int j )
                ( nurl_print ` ` )
                ( nurl_print . n kind )
                ( nurl_print ` ` )
                ( nurl_print ( nurl_str_float all ) )
                ( nurl_print ` ` )
                ( nurl_print ( nurl_str_float off ) )
                ( nurl_print ` ` )
                ( nurl_println ( nurl_str_float most ) )
            } {}
            ( copy_bytes . t p ( mapped_ptr m ) ( mapped_len m ) )
        } {}
        = j + j 1
    }
}

// What the environment asks to be done with every node.
: Watch { s dump s ref i force }

// SAFETY: `g` is ready for run_graph; `styles` has a row of STYLE floats for
// every count up to the line's tokens, which `main` checks; `spent` has 64
// words, more than there are operations. What run_graph returns is dropped here.
raw @ speak * Graph g * f32 styles Line line s dir Watch w * i spent → v {
    : *Ten ids . line ids
    : i t0 ( monotonic_ns )
    : *Ten style ( ten_head F32 2 )
    : *i d . style d
    = . d 0 1
    = . d 1 STYLE
    ( ten_room style )
    // The style depends on how much there is to say: a row for each count of
    // tokens, the zeros at the ends not counted.
    ( copy_bytes . style p # *u ( fat styles * STYLE - . ids n 2 ) * 4 STYLE )
    : *Ten speed ( ten_1 F32 1 )
    : *f32 sp ( tf speed )
    = . sp 0 # f32 . line speed
    : *i out ( words 2 )
    : *i clock ( words 1 )
    = . clock 0 t0
    ( run_graph g ids style speed out \ i k * Node n * i res → v {
        : i now ( monotonic_ns )
        = . spent . n op + . spent . n op - now . clock 0
        ? != # i . w dump 0 { ( dump_node . w dump k n res ) } {}
        ? | == . w force -2 == . w force k { ( force_node . w ref == . w force -2 k n res ) } {}
        = . clock 0 ( monotonic_ns )
    } )
    : *Ten wave # *Ten . out 0
    : *Ten dur # *Ten . out 1
    : i t1 ( monotonic_ns )
    ( write_wav ( string_data ( path_of dir . line name `.wav` ) ) ( tf wave ) . wave n )
    ( write_durations ( string_data ( path_of dir . line name `.dur` ) ) dur )
    : f took / # f - t1 t0 1000000000.0
    : f long / # f . wave n # f RATE
    ( say . line name )
    ( say `: ` )
    ( say_f long )
    ( say ` s of speech in ` )
    ( say_f took )
    ( say ` s, ` )
    ( say_f / took long )
    ( say ` s for each second\n` )
    ( ten_drop wave )
    ( ten_drop dur )
    ( ten_drop style )
    ( ten_drop speed )
    ( drop_words out )
    ( drop_words clock )
}

// SAFETY: `g` has been through number_ops, so `op` is below 64, the length of
// `spent` and of `done`.
raw @ show_profile * Graph g * i spent → v {
    : *i nodes . g nodes
    : *i done ( words 64 )
    : ~ i k 0
    ~ < k . g nnode {
        : *Node n # *Node . nodes k
        ? & == . done . n op 0 > . spent . n op 1000000 {
            ( say . n kind )
            ( say ` ` )
            ( say_f / # f . spent . n op 1000000000.0 )
            ( say ` s\n` )
        } {}
        = . done . n op 1
        = k + k 1
    }
    ( drop_words done )
}

// SAFETY: the two mappings live to the end of the function, past every use of
// `p` and of the styles; the script is read behind its length, and a line has
// to have a style in the voice before `speak` reads it.
unsafe @ main → i {
    ? != ( nurl_argc ) 5 {
        ( nurl_eprintln `usage: voice <model.onnx> <voice.bin> <script.txt> <outdir>` )
        ^ 2
    } {}
    : s threads ( getenv `VOICE_THREADS` )
    ? != # i ( getenv `VOICE_CLEAN_PHASE` ) 0 { = g_clean_phase 1 } {}
    ? != # i threads 0 { = g_threads ( imin 64 ( imax 1 ( atoll threads ) ) ) } {}
    : s force ( getenv `VOICE_FORCE` )
    : s ref ( getenv `VOICE_REF` )
    : i which ? | == # i force 0 == # i ref 0 -1 ? == 0 ( nurl_str_cmp force `all` ) -2 ( atoll force )
    : Watch watch @ Watch { ( getenv `VOICE_DUMP` ) ref which }
    : i t0 ( monotonic_ns )
    : *Graph g ( load_model ( nurl_argv 1 ) )
    ( number_ops g )
    ( say `model read in ` )
    ( say_f / # f - ( monotonic_ns ) t0 1000000000.0 )
    ( say ` s\n` )
    : MappedFile styles ( whole_file ( nurl_argv 2 ) )
    : MappedFile script ( whole_file ( nurl_argv 3 ) )
    : *u p ( mapped_ptr script )
    : i end ( mapped_len script )
    : *i spent ( words 64 )
    : ~ i at 0
    ~ < at end {
        : ~ i to at
        ~ & < to end != # i . p to 10 { = to + to 1 }
        ? > to + at 1 {
            : Line line ( parse_line p at to )
            : *Ten ids . line ids
            ( need <= * * 4 STYLE - . ids n 1 ( mapped_len styles ) `more tokens than the voice has styles for` )
            ( speak g # *f32 ( mapped_ptr styles ) line ( nurl_argv 4 ) watch spent )
            ( ten_drop ids )
            ( nurl_free . line name )
        } {}
        = at + to 1
    }
    ? != # i ( getenv `VOICE_PROFILE` ) 0 {
        ( show_profile g spent )
        ( say `most memory in tensors: ` )
        ( nurl_eprint_int / g_peak 1048576 )
        ( say ` MB\n` )
    } {}
    ^ 0
}
