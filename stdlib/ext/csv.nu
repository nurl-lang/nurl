// stdlib/ext/csv.nu — CSV reader/writer + bulk CSVTable
//
// Three complementary APIs:
//
//   Streaming, per row, nothing copied:
//     CSVRows        — goes through a text it is lent; the cells of the
//                      row it is at are borrowed `( Slice u )` views
//
//   Streaming, per-row:
//     CSVReader      — line-by-line scan, owns the input String
//     CSVDictReader  — rows as a ( Dict String ), a cell under its column's name
//     CSVWriter      — line-by-line writer over a FILE*
//     CSVDictWriter  — header-mapped writer
//
//   Bulk, in-memory:
//     CSVTable       — arena-backed table. One file buffer + (off, len)
//                      cell pairs into it. RFC 4180 quoting by default.
//                      Cells expose borrowed `( Slice u )` views
//                      (zero-copy, `csv_table_view`) or owned String
//                      copies on request (`csv_table_get`).
//
// Both layers share `CSVDialect` (delimiter, line terminator, quote
// byte). All readers and writers in this module honour RFC 4180
// quoting when `dialect.quote_char != 0`. Use `csv_dialect_unquoted`
// (`quote_char = 0`) for data known to be quote-free.
//
// CSVTable layout:
//
//   content     — owned file buffer; cells point into here
//   headers     — owned column-name Strings (deep copies of cells)
//   flat_cells  — [off0,len0,off1,len1,...]; off ≥ 0 means content[off..],
//                 off < 0 means escape_buf[-off-1..] (only for quoted
//                 cells with `""` escapes)
//   row_starts  — cell index of row r (cell index, NOT i64 index)
//   row_lens    — cell count of row r
//   escape_buf  — unescaped quoted-cell bytes
//
// Allocation profile (1 M-row × 8-col fixture): ~10 calloc / realloc
// total — one file buffer + 4 row-index vecs + headers. Per-cell
// String allocs are paid only on `csv_table_get` (owned-copy
// accessor); the `csv_table_view` path stays zero-copy.
//
// A cell is not NUL-terminated — it sits in the content (or escape)
// buffer — so its view is a `( Slice u )` that carries where it ends.
// Views are valid while the table lives.
//
// Memory: CSVReader, CSVDictReader, CSVWriter, CSVDictWriter and
// CSVTable are library handles (docs/MEMORY.md §7.6) — every copy is the
// same reader / writer / table, and the last owner releases it (a writer's
// last owner closes its file). `csv_reader_free` / `csv_dict_reader_free`
// / `csv_table_free` are early releases (optional); `csv_writer_close` /
// `csv_dict_writer_close` close the file now and say whether every row
// reached it; `csv_writer_ok` asks before that. A failed `csv_table_load*` returns an empty
// table that `csv_table_ok` answers F for (every accessor reads it as a table of no rows).

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/option.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/sort.nu`
$ `stdlib/std/cmp.nu`
$ `stdlib/std/dict.nu`
$ `stdlib/core/rcbox.nu`

// ── Dialect ────────────────────────────────────────────────────────

: CSVDialect {
    i delimiter  // byte value, e.g. 44 (',') or 9 ('\t')
    b crlf_terminator  // T = write '\r\n', F = write '\n'
    i quote_char  // RFC 4180 quote byte (34 = `"`); 0 disables quoting
}

@ csv_dialect_default → CSVDialect { ^ @ CSVDialect { 44 F 34 } }

@ csv_dialect_excel → CSVDialect { ^ @ CSVDialect { 44 T 34 } }

@ csv_dialect_excel_tab → CSVDialect { ^ @ CSVDialect { 9 T 34 } }

@ csv_dialect_unix → CSVDialect { ^ @ CSVDialect { 44 F 34 } }

// Unquoted dialect: every byte except delim/CR/LF is content. Use for
// data sets that NEVER contain quoted fields. A writer given a cell that
// needs a quote after all (a delimiter or a line break in it, or an empty
// one alone in its row) writes it as it is and says so: `csv_writer_ok`,
// `csv_writer_close` and `csv_table_write` answer F.
@ csv_dialect_unquoted → CSVDialect { ^ @ CSVDialect { 44 F 0 } }

// ── Shared row-vec helpers (streaming API) ─────────────────────────

// Let go of `row` now rather than at the end of its owner's scope.
@ _csv_row_free sink ( Vec String ) row → v {}

// ── CSVReader (per-row stream) ─────────────────────────────────────

: CSVReaderImpl {
    String content
    i pos
    CSVDialect dialect
}

// A CSVReader is a handle on its state in an rcbox (stdlib/core/rcbox.nu):
// every copy is the same state, and the last owner releases it.
: CSVReader { ( Shared CSVReaderImpl ) ctl }

@ CSVReader_share CSVReader h → CSVReader { ^ @ CSVReader { ( shared_clone [CSVReaderImpl] . h ctl ) } }

@ CSVReader_drop sink CSVReader h → v {}

@ __CSVReader_ptr CSVReader h → *CSVReaderImpl { ^ ( shared_ptr [CSVReaderImpl] . h ctl ) }

@ csv_reader_new String content → CSVReader {
    ^ ( csv_reader_new_dialect content ( csv_dialect_default ) )
}

// The reader scans its own copy of `content`.
@ csv_reader_new_dialect String content CSVDialect dia → CSVReader {
    ^ @ CSVReader { ( shared_new [CSVReaderImpl] @ CSVReaderImpl { ( string_clone content ) 0 dia } ) }
}

// Let go of `r` now rather than at the end of its owner's scope.
@ csv_reader_free sink CSVReader r → v {}

@ csv_reader_next CSVReader r__h → ?( Vec String ) {
    : *CSVReaderImpl r ( __CSVReader_ptr r__h )
    ( __csv_skip_blank r )
    ^ ( __csv_reader_next r )
}

// A line with nothing in it is no row. (`""` is one: a cell, empty.)
@ __csv_skip_blank * CSVReaderImpl r → v {
    : i n ( string_len . r content )
    : ~ b blank T
    ~ & blank < . r pos n {
        : i c ( string_get . r content . r pos )
        ? | == c 10 == c 13 { = . r pos + . r pos 1 } { = blank F }
    }
}

@ __csv_reader_next * CSVReaderImpl r → ?( Vec String ) {
    : i clen ( string_len . r content )
    : ~ i p . r pos
    ? >= p clen { ^ @ ?( Vec String ) { F # ( Vec String ) 0 } } {}

    : *u cd # *u ( string_data . r content )
    : i delim . . r dialect delimiter
    : i quote . . r dialect quote_char

    : ( Vec String ) row ( vec_with_cap [String] 8 )
    : ~ b in_row T

    ~ in_row {
        : ~ i cell_off 0
        : ~ i cell_len 0
        : ~ b is_quoted F

        ? & != quote 0 < p clen {
            ? == # i . cd p quote { = is_quoted T } {}
        } {}

        ? is_quoted {
            = p + p 1  // skip opening quote
            : i scan_start p
            : String cell_buf ( string_new )
            : ~ b had_escape F
            : ~ b cq_done F
            ~ ! cq_done {
                ? >= p clen { = cq_done T } {
                    : i c # i . cd p
                    ? == c quote {
                        : i p1 + p 1
                        : ~ b is_escape F
                        ? < p1 clen {
                            ? == # i . cd p1 quote { = is_escape T } {}
                        } {}
                        ? is_escape {
                            ( string_push_char cell_buf quote )
                            = p + p 2
                            = had_escape T
                        } { = cq_done T }
                    } {
                        ( string_push_char cell_buf c )
                        = p + p 1
                    }
                }
            }
            ( vec_push [String] row cell_buf )
            ? < p clen {
                ? == # i . cd p quote { = p + p 1 } {}
            } {}
        } {
            : i field_start p
            : ~ b done F
            ~ ! done {
                ? >= p clen { = done T } {
                    : i c # i . cd p
                    ? == c delim { = done T } {
                        ? | == c 10 == c 13 { = done T } { = p + p 1 }
                    }
                }
            }
            ( vec_push [String] row ( string_from_bytes # *u + # i cd field_start - p field_start ) )
        }

        : ~ b sep_found F
        : ~ b after_delim F
        ~ & ! sep_found < p clen {
            : i c # i . cd p
            ? == c delim {
                = p + p 1
                = sep_found T
                = after_delim T
            } {
                ? == c 10 {
                    = p + p 1
                    = in_row F
                    = sep_found T
                } {
                    ? == c 13 {
                        = p + p 1
                        ? < p clen {
                            : i nx # i . cd p
                            ? == nx 10 { = p + p 1 } {}
                        } {}
                        = in_row F
                        = sep_found T
                    } { = p + p 1 }
                }
            }
        }
        ? >= p clen {
            // (The text ends in a delimiter: the cell after it is empty.)
            ? after_delim { ( vec_push [String] row ( string_new ) ) } {}
            = in_row F
        } {}
    }

    = . r pos p
    ^ @ ?( Vec String ) { T row }
}

// ── CSVDictReader ──────────────────────────────────────────────────

: CSVDictReaderImpl {
    ( Vec String ) header
    CSVReader reader
}

// A CSVDictReader is a handle on its state in an rcbox: every copy is the
// same reader, and the last owner releases it (its header and its share
// of the row reader go with it).
: CSVDictReader { ( Shared CSVDictReaderImpl ) ctl }

@ CSVDictReader_share CSVDictReader h → CSVDictReader { ^ @ CSVDictReader { ( shared_clone [CSVDictReaderImpl] . h ctl ) } }

@ CSVDictReader_drop sink CSVDictReader h → v {}

@ __CSVDictReader_ptr CSVDictReader h → *CSVDictReaderImpl { ^ ( shared_ptr [CSVDictReaderImpl] . h ctl ) }

// The dict reader keeps its own share of `r`: it reads on from where `r`
// stands, and the caller's handle stays valid.
@ csv_dict_reader_new CSVReader r → CSVDictReader {
    : ?( Vec String ) h_opt ( csv_reader_next r )
    : ( Vec String ) h ( opt_unwrap_or [( Vec String )] h_opt ( vec_new [String] ) )
    ^ @ CSVDictReader { ( shared_new [CSVDictReaderImpl] @ CSVDictReaderImpl { h ( CSVReader_share r ) } ) }
}

// The next row, its cells under the names the header gives them, in the
// header's order (std/dict.nu: `( dict_get [String] row `name` )`). Of two
// columns with one name the later one's cell is there; a cell past the header
// is not.
@ csv_dict_reader_next CSVDictReader dr__h → ?( Dict String ) {
    : *CSVDictReaderImpl dr ( __CSVDictReader_ptr dr__h )
    ?? ( csv_reader_next . dr reader ) {
        T row → {
            : ( Dict String ) out ( dict_new [String] )
            : ( Vec String ) names . dr header
            : ~ i k 0
            ~ && < k ( vec_len [String] names ) < k ( vec_len [String] row ) {
                : b _new ( dict_set_bytes [String] out ( string_bytes ( vec_at [String] names k ) ) ( string_clone ( vec_at [String] row k ) ) )
                = k + k 1
            }
            ^ @ ?( Dict String ) { T out }
        }
        F → { ^ @ ?( Dict String ) { F ( dict_new [String] ) } }
    }
}

// Let go of `dr` now rather than at the end of its owner's scope.
@ csv_dict_reader_free sink CSVDictReader dr → v {}

// ── CSVWriter (per-row stream over a FILE*) ───────────────────────

: CSVWriterImpl {
    * v f  // the FILE*, 0 once closed
    i delimiter
    b crlf_terminator
    i quote_char
    b lost  // a cell was written that the dialect cannot hold
}

// The file is the one part the compiler does not manage: the last owner
// closes it if csv_writer_close did not.
% Drop CSVWriterImpl {
    @ drop CSVWriterImpl w → v {
        ? != 0 # i . w f { ( nurl_file_close . w f ) } {}
    }
}

// A CSVWriter is a handle on its state in an rcbox: every copy is the same
// writer, and the last owner closes and releases it.
: CSVWriter { ( Shared CSVWriterImpl ) ctl }

@ CSVWriter_share CSVWriter h → CSVWriter { ^ @ CSVWriter { ( shared_clone [CSVWriterImpl] . h ctl ) } }

@ CSVWriter_drop sink CSVWriter h → v {}

@ __CSVWriter_ptr CSVWriter h → *CSVWriterImpl { ^ ( shared_ptr [CSVWriterImpl] . h ctl ) }

@ csv_writer_new s path → CSVWriter {
    ^ ( csv_writer_new_with path ( csv_dialect_default ) )
}

@ csv_writer_new_with s path CSVDialect dia → CSVWriter {
    : *v f ( nurl_file_open path `w` )
    ^ @ CSVWriter { ( shared_new [CSVWriterImpl] @ CSVWriterImpl { f . dia delimiter . dia crlf_terminator . dia quote_char F } ) }
}

@ csv_writer_writerow CSVWriter w__h ( Vec String ) row → v {
    : *CSVWriterImpl w ( __CSVWriter_ptr w__h )
    : *v file . w f
    ? == 0 # i file { ^ } {}
    : i n ( vec_len [String] row )
    : i delim . w delimiter
    : i quote . w quote_char
    : ~ i i 0
    ~ < i n {
        : String cell ( vec_at [String] row i )
        ? ! ( __csv_write_cell file # *u ( string_data cell ) ( string_len cell ) delim quote == n 1 ) { = . w lost T } {}
        ? < i - n 1 { ( nurl_file_write_byte file delim ) } {}
        = i + i 1
    }
    ? . w crlf_terminator { ( nurl_file_write file `\r\n` ) } { ( nurl_file_write file `\n` ) }
}

// Is the file open, and every row so far on its way to it? F for a path that
// could not be opened, after a write that failed or a cell that needs a quote
// the dialect does not have, and once it is closed.
@ csv_writer_ok CSVWriter w__h → b {
    : *CSVWriterImpl w ( __CSVWriter_ptr w__h )
    ^ & & != 0 # i . w f ! . w lost == 0 # i ( ferror # *u . w f )
}

// Close the file now (a later row goes nowhere); the writer itself goes with
// its last owner. T when every row reached the file: it was open, no write
// failed, the last one included, and no cell needed a quote the dialect does
// not have. F for one that is closed already.
@ csv_writer_close CSVWriter w__h → b {
    : *CSVWriterImpl w ( __CSVWriter_ptr w__h )
    ? == 0 # i . w f { ^ F } {}
    : i rc ( nurl_file_close . w f )
    = . w f # *v 0
    ^ & == 0 rc ! . w lost
}

// ── CSVDictWriter ──────────────────────────────────────────────────

: CSVDictWriterImpl {
    ( Vec String ) fieldnames
    CSVWriter writer
}

// A CSVDictWriter is a handle on its state in an rcbox: every copy is the
// same writer, and the last owner releases it (with its share of the
// row writer).
: CSVDictWriter { ( Shared CSVDictWriterImpl ) ctl }

@ CSVDictWriter_share CSVDictWriter h → CSVDictWriter { ^ @ CSVDictWriter { ( shared_clone [CSVDictWriterImpl] . h ctl ) } }

@ CSVDictWriter_drop sink CSVDictWriter h → v {}

@ __CSVDictWriter_ptr CSVDictWriter h → *CSVDictWriterImpl { ^ ( shared_ptr [CSVDictWriterImpl] . h ctl ) }

// The dict writer keeps its own copy of `fieldnames` and its own share of
// `w`.
@ csv_dict_writer_new CSVWriter w ( Vec String ) fieldnames → CSVDictWriter {
    ^ @ CSVDictWriter { ( shared_new [CSVDictWriterImpl] @ CSVDictWriterImpl { ( vec_clone [String] fieldnames ) ( CSVWriter_share w ) } ) }
}

@ csv_dict_writer_writeheader CSVDictWriter dw__h → v {
    : *CSVDictWriterImpl dw ( __CSVDictWriter_ptr dw__h )
    ( csv_writer_writerow . dw writer . dw fieldnames )
}

// Write the cells of `row` that have a field's name, in the order of the
// fields; a field the row does not have is an empty cell.
@ csv_dict_writer_writerow CSVDictWriter dw__h ( Dict String ) row → v {
    : *CSVDictWriterImpl dw ( __CSVDictWriter_ptr dw__h )
    : ( Vec String ) names . dw fieldnames
    : ( Vec String ) line ( vec_with_cap [String] ( vec_len [String] names ) )
    ~ name names {
        ( vec_push [String] line ?? ( dict_get_bytes [String] row ( string_bytes name ) ) { T v → ( string_clone v ) F → ( string_new ) } )
    }
    ( csv_writer_writerow . dw writer line )
}

// Close the underlying file now, with csv_writer_close's answer.
@ csv_dict_writer_close CSVDictWriter dw__h → b {
    : *CSVDictWriterImpl dw ( __CSVDictWriter_ptr dw__h )
    ^ ( csv_writer_close . dw writer )
}

// ── CSVRows: a row at a time, nothing copied ───────────────────────
//
//   : ~ CSVRows rows ( csv_rows ( string_bytes text ) ( csv_dialect_default ) )
//   ~ ( csv_rows_next rows ) {
//       = sum + sum ( slice_parse_float ( csv_rows_cell rows 4 ) )
//   }
//
// The text is lent for as long as the CSVRows lives, and a cell's view until
// the next `csv_rows_next`. A line with nothing in it is no row; what is one
// has the cells `csv_reader_next` gives. A header is the first row like any
// other.
//
// The text is gone through 64 bytes at a time: a bit for each that is a
// delimiter, a quote or the end of a line, and from bit to bit from there.

: CSVRows {
    ( Slice u ) text
    i at  // where the next row begins
    i block  // the 64 bytes whose marks are at hand…
    u64 marks  // …and those not passed yet
    i delim
    i quote  // or -1
    i n  // cells in the row
    ( Vec i ) cells  // their places and lengths; below 0: in `plain`, from -place - 1 on
    ( Vec u ) plain  // the cells of the row that had a doubled quote
}

@ csv_rows ( Slice u ) text CSVDialect dia → CSVRows {
    ^ @ CSVRows { text 0 -64 0 . dia delimiter ? == . dia quote_char 0 -1 . dia quote_char 0 ( vec_zeroed [i] 32 ) ( vec_new [u] ) }
}

inline @ __csv_marks16 v128 x v128 delim v128 quote → u64 {
    ^ | | ( nurl_v128_eqmask8 x delim ) ( nurl_v128_eqmask8 x quote )
    | ( nurl_v128_eqmask8 x ( nurl_v128_bcast8 10 ) ) ( nurl_v128_eqmask8 x ( nurl_v128_bcast8 13 ) )
}

// The marks of the 64 bytes from `at` on; none past the end.
inline @ __csv_marks ( Slice u ) text i at i delim i quote → u64 {
    : v128 d ( nurl_v128_bcast8 delim )
    : v128 q ( nurl_v128_bcast8 ? < quote 0 10 quote )
    ? <= at - ( slice_len [u] text ) 64 {
        ^ | | ( __csv_marks16 ( slice_v128 text at ) d q ) << ( __csv_marks16 ( slice_v128 text + at 16 ) d q ) 16
        | << ( __csv_marks16 ( slice_v128 text + at 32 ) d q ) 32 << ( __csv_marks16 ( slice_v128 text + at 48 ) d q ) 48
    } {}
    ^ | | ( __csv_marks16 ( slice_v128_padded text at ) d q ) << ( __csv_marks16 ( slice_v128_padded text + at 16 ) d q ) 16
    | << ( __csv_marks16 ( slice_v128_padded text + at 32 ) d q ) 32 << ( __csv_marks16 ( slice_v128_padded text + at 48 ) d q ) 48
}

// Where the next mark is, passed with that; the text's length where there is
// none.
inline @ __csv_mark inout CSVRows r → i {
    : i n ( slice_len [u] . r text )
    ~ == . r marks 0 {
        = . r block + . r block 64
        ? >= . r block n {
            = . r block n
            ^ n
        } {}
        = . r marks ( __csv_marks . r text . r block . r delim . r quote )
    }
    : i at + . r block # i ( nurl_ctz . r marks )
    = . r marks & . r marks - . r marks 1
    ^ at
}

// On to the next row; F where there is none.
simd @ csv_rows_next inout CSVRows r → b {
    : ( Slice u ) text . r text
    : i n ( slice_len [u] text )
    ( vec_clear [u] . r plain )
    : ~ i cell 0
    ~ T {
        : i first . r at
        ? >= first n { = . r n 0 ^ F } {}
        : ~ i from first
        : ~ b more T
        ~ more {
            : ~ i place from
            : ~ i len 0
            : ~ i end 0
            ? & >= . r quote 0 == ( slice_byte text from ) . r quote {
                = place + from 1
                = end ( __csv_quoted r from )
                ? < . r n 0 {
                    // (what `plain` took of it)
                    = place . r n
                    = len + + ( vec_len [u] . r plain ) . r n 1
                } { = len - . r n + from 1 }
            } {
                = end ( __csv_mark r )
                ~ & < end n == ( slice_byte text end ) . r quote { = end ( __csv_mark r ) }
                = len - end from
            }
            ? > + * 2 cell 2 ( vec_len [i] . r cells ) { ( vec_resize_zeroed [i] . r cells * 4 + cell 1 ) } {}
            ( vec_put [i] . r cells * 2 cell place )
            ( vec_put [i] . r cells + * 2 cell 1 len )
            = cell + cell 1
            // (A text that ends in a delimiter has one cell more, empty.)
            = more & < end n == ( slice_byte text end ) . r delim
            = from + end 1
        }
        ? & < - from 1 n == ( slice_byte text - from 1 ) 13 {
            ? == ( slice_byte text from ) 10 {
                : i _lf ( __csv_mark r )
                = from + from 1
            } {}
        } {}
        = . r at from
        // (A blank line: one cell, empty and not quoted.)
        ? & & == cell 1 == ( vec_at [i] . r cells 1 ) 0 != ( slice_byte text first ) . r quote {
            = cell 0
        } {
            = . r n cell
            ^ T
        }
    }
    ^ F
}

// The cell that begins with the quote at `from`: where the delimiter or the
// line's end behind it is. In r.n, where its text ends; or, where a doubled
// quote made `plain` take it, where that begins, as `cells` has it.
@ __csv_quoted inout CSVRows r i from → i {
    : ( Slice u ) text . r text
    : i n ( slice_len [u] text )
    : i before ( vec_len [u] . r plain )
    : ~ b doubled F
    : ~ i done + from 1  // up to here `plain` has it
    : ~ i at ( __csv_mark r )  // the opening one
    ~ T {
        = at ( __csv_mark r )
        ? >= at n { break } {}
        ? != ( slice_byte text at ) . r quote { continue } {}
        ? != ( slice_byte text + at 1 ) . r quote { break } {}
        : i _second ( __csv_mark r )
        ( bytes_extend_slice . r plain ( slice_window [u] text done - + at 1 done ) )
        = doubled T
        = done + at 2
    }
    ? doubled {
        ? < done at { ( bytes_extend_slice . r plain ( slice_window [u] text done - at done ) ) } {}
        = . r n - - 0 before 1
    } { = . r n at }
    // What stands between the closing quote and the next delimiter is passed
    // over.
    ? >= at n { ^ n } {}
    : ~ i end ( __csv_mark r )
    ~ & < end n == ( slice_byte text end ) . r quote { = end ( __csv_mark r ) }
    ^ end
}

// How many cells the row has.
@ csv_rows_len CSVRows r → i { ^ . r n }

// The row's cell `k`, as a view: of the text, or of the CSVRows where a doubled
// quote had to be made one. The empty view past the last.
@ csv_rows_cell CSVRows r i k → ( Slice u ) {
    ? >= # u64 k # u64 . r n { ^ ( slice_empty [u] ) } {}
    : i place ( vec_at [i] . r cells * 2 k )
    : i len ( vec_at [i] . r cells + * 2 k 1 )
    ? >= place 0 { ^ ( slice_window [u] . r text place len ) } {}
    ^ ( slice_window [u] ( slice_from_vec [u] . r plain ) - - 0 place 1 len )
}

// ── CSVTable: arena-backed bulk container ──────────────────────────

: CSVTableImpl {
    String content
    ( Vec String ) headers
    ( Vec i ) flat_cells  // [off0,len0,off1,len1,...]
    ( Vec i ) row_starts  // cell-index of row r
    ( Vec i ) row_lens  // cell count of row r
    ( Vec u ) escape_buf  // unescaped quoted-cell bytes
    // off ≥ 0 → into content[]
    // off  < 0 → into escape_buf[-off-1..]
    //
    // P3b: schema-typed pre-parse caches. When a load path is told
    // a column is float-typed, that column's per-row parsed double
    // is appended to typed_floats during the byte-walk (cache-hot,
    // no second pass). typed_float_col is the column index whose
    // values typed_floats holds; -1 means the cache is unused.
    // Filter / aggregate APIs that recognise the cache read the
    // pre-parsed value instead of re-parsing the cell text.
    ( Vec f ) typed_floats
    i typed_float_col
    b failed  // a failed csv_table_load*: empty, csv_table_ok F
}

// A CSVTable is a handle on its state in an rcbox (stdlib/core/rcbox.nu):
// every copy is the same state, and the last owner releases it.
: CSVTable { ( Shared CSVTableImpl ) ctl }

@ CSVTable_share CSVTable h → CSVTable { ^ @ CSVTable { ( shared_clone [CSVTableImpl] . h ctl ) } }

@ CSVTable_drop sink CSVTable h → v {}

@ __CSVTable_ptr CSVTable h → *CSVTableImpl { ^ ( shared_ptr [CSVTableImpl] . h ctl ) }

@ csv_table_new → CSVTable {
    ^ @ CSVTable { ( shared_new [CSVTableImpl] @ CSVTableImpl {
            ( string_new ) ( vec_new [String] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] )
            ( vec_new [u] ) ( vec_new [f] ) - 0 1 F
        } ) }
}

// What a failed `csv_table_load*` returns: a table of no rows (so every
// accessor reads it as one) that csv_table_ok answers F for.
@ __csv_table_failed → CSVTable {
    ^ @ CSVTable { ( shared_new [CSVTableImpl] @ CSVTableImpl {
            ( string_new ) ( vec_new [String] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] )
            ( vec_new [u] ) ( vec_new [f] ) - 0 1 T
        } ) }
}

// F for the table a failed `csv_table_load*` returns, and a
// `csv_table_select_cols` that found none of its columns.
@ csv_table_ok CSVTable t → b {
    ? == 0 # i . t ctl { ^ F } {}
    ^ ! . ( __CSVTable_ptr t ) failed
}

// The table's own header Strings, lent (valid while the table lives).
@ csv_table_headers CSVTable t__h → ( Vec String ) {
    : *CSVTableImpl t ( __CSVTable_ptr t__h )
    ^ . t headers
}

// The pre-parsed float column of a `*_typed_f` load (see P3b below),
// lent, and the column it caches (-1: no cache).
@ csv_table_typed_floats CSVTable t__h → ( Vec f ) {
    : *CSVTableImpl t ( __CSVTable_ptr t__h )
    ^ . t typed_floats
}

@ csv_table_typed_float_col CSVTable t__h → i {
    : *CSVTableImpl t ( __CSVTable_ptr t__h )
    ^ . t typed_float_col
}

// Let go of `t` now rather than at the end of its owner's scope.
@ csv_table_free sink CSVTable t → v {}

@ csv_table_n_rows CSVTable t__h → i { ^ ( __csv_n_rows ( __CSVTable_ptr t__h ) ) }

@ __csv_n_rows * CSVTableImpl t → i { ^ ( vec_len [i] . t row_starts ) }

@ csv_table_n_cols CSVTable t__h → i {
    : *CSVTableImpl t ( __CSVTable_ptr t__h )
    ^ ( vec_len [String] . t headers )
}

@ csv_table_n_cells_in_row CSVTable t__h i row → i {
    : *CSVTableImpl t ( __CSVTable_ptr t__h )
    : i nr ( __csv_n_rows t )
    ? | < row 0 >= row nr { ^ 0 } {}
    : *i rlp ( vec_data [i] . t row_lens )
    ^ . rlp row
}

// Borrowed view of (row, col): the cell's bytes and their length (a cell
// is not NUL-terminated, so a plain `s` of it read on past its end). The
// empty view when (row, col) is out of range.
//
// Cells whose underlying offset is < 0 came from a quoted field with
// embedded `""` escapes — the materialized bytes live in
// `t.escape_buf` at index `-off - 1`. Unquoted cells and quoted cells
// without escapes both stay zero-copy into `t.content`.
//
// The view is of the table: it is read through `t` bound to the table's
// state (not through a bare pointer), so the borrow checker holds it to
// `t__h` — it ends when the table is released, as a Vec's view does.
@ csv_table_view CSVTable t__h i row i col → ( Slice u ) {
    : i pi ( __csv_pair_idx ( __CSVTable_ptr t__h ) row col )
    ? < pi 0 { ^ ( slice_empty [u] ) } {}
    // (read straight out of the handle: a pointer bound first would not
    // carry the borrow)
    : CSVTableImpl t . ( __CSVTable_ptr t__h ) 0
    : *i fcp ( vec_data [i] . t flat_cells )
    : i off . fcp pi
    : i len . fcp + pi 1
    ? >= off 0 { ^ ( slice_from_raw [u] # *u + # i ( string_data . t content ) off len ) } {}
    ^ ( slice_from_raw [u] # *u + # i ( vec_data [u] . t escape_buf ) - 0 + off 1 len )
}

inline @ __csv_min i a i b → i { ? < a b { ^ a } {} ^ b }

// Where (row, col)'s (offset, length) pair starts in flat_cells (see the
// layout above), or -1 when (row, col) is out of range: the one bounds
// check every cell accessor makes.
inline @ __csv_pair_idx * CSVTableImpl t i row i col → i {
    ? | < row 0 >= row ( vec_len [i] . t row_starts ) { ^ -1 } {}
    ? | < col 0 >= col . ( vec_data [i] . t row_lens ) row { ^ -1 } {}
    ^ * + . ( vec_data [i] . t row_starts ) row col 2
}

@ csv_table_view_len CSVTable t__h i row i col → i { ^ ( __csv_view_len ( __CSVTable_ptr t__h ) row col ) }

@ __csv_view_len * CSVTableImpl t i row i col → i {
    : i pi ( __csv_pair_idx t row col )
    ? < pi 0 { ^ 0 } {}
    ^ . ( vec_data [i] . t flat_cells ) + pi 1
}

// Owned String copy of (row, col), one per call (the caller's).
@ csv_table_get CSVTable t__h i row i col → ?String { ^ ( __csv_get ( __CSVTable_ptr t__h ) row col ) }

@ __csv_get * CSVTableImpl t i row i col → ?String {
    : i pi ( __csv_pair_idx t row col )
    ? < pi 0 { ^ @ ?String { F # String 0 } } {}
    : *i fcp ( vec_data [i] . t flat_cells )
    : i off . fcp pi
    : ~ * u src # *u + # i ( string_data . t content ) off
    ? < off 0 { = src # *u + # i ( vec_data [u] . t escape_buf ) - 0 + off 1 } {}
    ^ @ ?String { T ( string_from_bytes src . fcp + pi 1 ) }
}

// Index of a column by header name (case-sensitive). None if absent.
@ csv_table_col_index CSVTable t__h s name → ?i { ^ ( __csv_col_index ( __CSVTable_ptr t__h ) name ) }

@ __csv_col_index * CSVTableImpl t s name → ?i {
    : ( Vec String ) hs . t headers
    : i n ( vec_len [String] hs )
    : *String hp ( vec_data [String] hs )
    : ~ i i 0
    ~ < i n {
        : String h . hp i
        ? == ( nurl_str_eq ( string_data h ) name ) 1 {
            ^ @ ?i { T i }
        } {}
        = i + i 1
    }
    ^ @ ?i { F 0 }
}

// Borrowed view by column name; the empty view on a miss.
@ csv_table_view_by_name CSVTable t__h i row s name → ( Slice u ) {
    : *CSVTableImpl t ( __CSVTable_ptr t__h )
    : ?i col_opt ( __csv_col_index t name )
    ?? col_opt {
        T col → { ^ ( csv_table_view t__h row col ) }
        F → { ^ ( slice_empty [u] ) }
    }
}

// Owned String by column name. None if column missing or row out of
// range. Caller frees.
@ csv_table_get_by_name CSVTable t__h i row s name → ?String {
    : *CSVTableImpl t ( __CSVTable_ptr t__h )
    : ?i col_opt ( __csv_col_index t name )
    ?? col_opt {
        T col → { ^ ( __csv_get t row col ) }
        F → { ^ @ ?String { F # String 0 } }
    }
}

// ── Typed column extraction ────────────────────────────────────────
//
// One-shot single-column type coercion. Returns an owned Vec[i] /
// Vec[f] indexed by ORIGINAL row order — same indexing as the row
// argument to a `csv_table_filter` predicate. Caller frees with the
// usual `vec_free [i] / [f]`.
//
// Use case: hot per-row predicates. Caller pre-parses the numeric
// column once, then the predicate does a single load instead of
// `nurl_parse_float_range` per call. Lifecycle: extract → use
// inside the filter closure → free.
//
// Unparseable cells coerce to 0 / 0.0 (matches `csv_table_sort_by_*`
// semantics). Out-of-range `col` yields a Vec of zeros (no error).

@ csv_table_extract_col_i64 CSVTable t__h i col → ( Vec i ) {
    : *CSVTableImpl t ( __CSVTable_ptr t__h )
    : i n ( __csv_n_rows t )
    : ( Vec i ) out ( vec_with_cap [i] n )
    ? <= n 0 { ^ out } {}
    ( vec_reserve [i] out n )
    : *i outp ( vec_data [i] out )
    : *u cd # *u ( string_data . t content )
    : *u eb ( vec_data [u] . t escape_buf )
    : *i fcp ( vec_data [i] . t flat_cells )
    : *i rsp ( vec_data [i] . t row_starts )
    : *i rlp ( vec_data [i] . t row_lens )
    : b col_neg < col 0
    : ~ i ri 0
    ~ < ri n {
        : ~ i v 0
        ? col_neg {} {
            : i row_count . rlp ri
            ? < col row_count {
                : i row_first . rsp ri
                : i cell_idx + row_first col
                : i off . fcp * cell_idx 2
                : i len . fcp + * cell_idx 2 1
                ? > len 0 {
                    : ~ s src # s 0
                    ? >= off 0 { = src # s + # i cd off }
                    { = src # s + # i eb - 0 + off 1 }
                    = v ( nurl_parse_int_range src len )
                } {}
            } {}
        }
        = . outp ri v
        = ri + ri 1
    }
    : b _r ( vec_set_len [i] out n )
    ^ out
}

@ csv_table_extract_col_f64 CSVTable t__h i col → ( Vec f ) {
    : *CSVTableImpl t ( __CSVTable_ptr t__h )
    : i n ( __csv_n_rows t )
    : ( Vec f ) out ( vec_with_cap [f] n )
    ? <= n 0 { ^ out } {}
    ( vec_reserve [f] out n )
    : *f outp ( vec_data [f] out )
    : *u cd # *u ( string_data . t content )
    : *u eb ( vec_data [u] . t escape_buf )
    : *i fcp ( vec_data [i] . t flat_cells )
    : *i rsp ( vec_data [i] . t row_starts )
    : *i rlp ( vec_data [i] . t row_lens )
    : b col_neg < col 0
    : ~ i ri 0
    ~ < ri n {
        : ~ f v 0.0
        ? col_neg {} {
            : i row_count . rlp ri
            ? < col row_count {
                : i row_first . rsp ri
                : i cell_idx + row_first col
                : i off . fcp * cell_idx 2
                : i len . fcp + * cell_idx 2 1
                ? > len 0 {
                    : ~ s src # s 0
                    ? >= off 0 { = src # s + # i cd off }
                    { = src # s + # i eb - 0 + off 1 }
                    = v ( nurl_fast_atof src len )
                } {}
            } {}
        }
        = . outp ri v
        = ri + ri 1
    }
    : b _r ( vec_set_len [f] out n )
    ^ out
}

// ── Parsing ────────────────────────────────────────────────────────
//
// Single-pass arena parser. Cells are written as (offset, length)
// pairs into `flat_cells` directly via raw pointer arithmetic — each
// `vec_push` would cost two unavoidable FFI calls (`nurl_peek` ctl
// read + `nurl_poke` len bump) and `runtime.o` is built without LTO,
// so those calls don't inline. By calling `vec_reserve` + `vec_data`
// once per ROW (~2 FFI × n_rows) and doing cell stores as raw memory
// writes, we trade ~32 M FFI calls per million rows for ~5 M.
//
// Earlier failed approaches (removed 2026-05-24):
//   • bulk C parser `nurl_csv_parse_arena`: large up-front contiguous
//     reservation page-faulted across the buffer.
//   • per-row C scanner `nurl_csv_scan_row_pairs`: 1 M FFI calls +
//     transfer copy from C buffer to flat_cells via vec_push brought
//     back the per-cell FFI cost.
@ __csv_parse_content * CSVTableImpl t CSVDialect dia → v {
    : *u cd # *u ( string_data . t content )
    : i clen ( string_len . t content )
    : i delim . dia delimiter
    : i quote . dia quote_char

    // The index is sized once, from the newline count: every row but
    // the last ends in a '\n', so a file has at most nl_n + 1 rows (a
    // quoted line break only makes that an over-estimate, whose unused
    // tail is never touched). row_starts / row_lens get one slot per
    // row now; flat_cells gets room for the header row here and for
    // the body once the header's column count is known. A file the
    // estimate misses (bare-CR line ends, ragged rows wider than the
    // header) grows past it: every cell and row store checks the
    // capacity first, a compare of two locals.
    : i nl_n ( nurl_count_byte # s cd clen 10 )
    ( vec_reserve [i] . t row_starts + nl_n 1 )
    ( vec_reserve [i] . t row_lens + nl_n 1 )
    ( vec_reserve [i] . t flat_cells 64 )
    ? >= . t typed_float_col 0 {
        // One value per body row (+2 for the headerless edge cases).
        ( vec_reserve [f] . t typed_floats + nl_n 2 )
    } {}
    : ~ * i fcp ( vec_data [i] . t flat_cells )
    : ~ i fc_cap ( vec_cap [i] . t flat_cells )
    : ~ * i rsp_w ( vec_data [i] . t row_starts )
    : ~ * i rlp_w ( vec_data [i] . t row_lens )
    : ~ i rs_cap ( __csv_min ( vec_cap [i] . t row_starts ) ( vec_cap [i] . t row_lens ) )

    // flat_cells' length is committed at the end (and before a growth,
    // so the realloc keeps the row being written); until then wi and
    // fc_len are the truth.
    : ~ i fc_len 0  // committed flat_cells length (i64 slots)
    : ~ i row_w 0  // committed body-row count

    : ~ i pos 0
    : ~ b first_row T

    // Unquoted-cell path uses the SSE2-vectorised `nurl_scan_byte3`
    // helper (16 bytes/iter looking for delim/CR/LF simultaneously)
    // for the per-cell scan; quoted cells fall back to the per-byte
    // NURL loop.

    ~ < pos clen {
        : i row_first_i64 fc_len
        : i row_first_cell / row_first_i64 2

        // Per-cell scanner. Each iteration produces ONE cell pair
        // (cell_off, cell_len) and advances past one trailing
        // delim / CR / LF / EOF.  cell_off ≥ 0 means the bytes live
        // in `cd[off..off+len]`; cell_off < 0 means the bytes were
        // unescaped into `escape_buf[-off-1..]` (only happens for
        // quoted cells containing `""` escapes).
        : ~ i p pos
        : ~ i wi row_first_i64
        : ~ b in_row T
        ~ in_row {
            : ~ i cell_off 0
            : ~ i cell_len 0
            : ~ b is_quoted F

            ? & != quote 0 < p clen {
                ? == # i . cd p quote { = is_quoted T } {}
            } {}

            ? is_quoted {
                = p + p 1  // skip opening quote
                : i scan_start p
                : ~ b had_escape F
                : ~ i esc_buf_start 0
                : ~ b cq_done F
                ~ ! cq_done {
                    ? >= p clen { = cq_done T } {
                        : i c # i . cd p
                        ? == c quote {
                            : i p1 + p 1
                            : ~ b is_escape F
                            ? < p1 clen {
                                ? == # i . cd p1 quote { = is_escape T } {}
                            } {}
                            ? is_escape {
                                ? ! had_escape {
                                    : i eb_len ( vec_len [u] . t escape_buf )
                                    = esc_buf_start eb_len
                                    : i pre_len - p scan_start
                                    ? > pre_len 0 {
                                        ( vec_reserve [u] . t escape_buf + eb_len + pre_len 16 )
                                        : *u ebw ( vec_data [u] . t escape_buf )
                                        : ~ i j 0
                                        ~ < j pre_len {
                                            = . ebw + eb_len j # u . cd + scan_start j
                                            = j + j 1
                                        }
                                        : b _r ( vec_set_len [u] . t escape_buf + eb_len pre_len )
                                    } {}
                                    = had_escape T
                                } {}
                                ( vec_push [u] . t escape_buf # u quote )
                                = p + p 2
                            } { = cq_done T }
                        } {
                            ? had_escape {
                                ( vec_push [u] . t escape_buf # u c )
                            } {}
                            = p + p 1
                        }
                    }
                }
                ? had_escape {
                    : i eb_end ( vec_len [u] . t escape_buf )
                    = cell_off - 0 + esc_buf_start 1
                    = cell_len - eb_end esc_buf_start
                } {
                    = cell_off scan_start
                    = cell_len - p scan_start
                }
                // Skip closing quote if we landed on one.
                ? < p clen {
                    ? == # i . cd p quote { = p + p 1 } {}
                } {}
            } {
                // Unquoted cell: SSE2-vectorised C scanner finds the
                // next delim / '\n' / '\r' in 16-byte chunks. With
                // LTO the FFI inlines completely — net ~5-10 ns per
                // cell vs the ~20 ns NURL bytecode scalar loop on
                // typical 10-byte cells, ~50 ns saved on wide cells.
                // Drops load by ~30 ms on 1 M-row × 8-col CSV.
                : i field_start p
                : i scan_off ( nurl_scan_byte3 # s + # i cd p - clen p delim 10 13 )
                = p + p scan_off
                = cell_off field_start
                = cell_len - p field_start
            }

            ? > + wi 2 fc_cap {
                // Doubles (amortised O(1)); the length covers the
                // row's cells so far, so the move keeps them.
                : b _gl ( vec_set_len [i] . t flat_cells wi )
                ( vec_reserve [i] . t flat_cells 2 )
                = fcp ( vec_data [i] . t flat_cells )
                = fc_cap ( vec_cap [i] . t flat_cells )
            } {}
            = . fcp wi cell_off
            = . fcp + wi 1 cell_len
            = wi + wi 2

            // Advance past separator. Bonus bytes between a closing
            // quote and the next separator are silently consumed.
            : ~ b sep_found F
            : ~ b after_delim F
            ~ & ! sep_found < p clen {
                : i c # i . cd p
                ? == c delim {
                    = p + p 1
                    = sep_found T
                    = after_delim T
                } {
                    ? == c 10 {
                        = p + p 1
                        = in_row F
                        = sep_found T
                    } {
                        ? == c 13 {
                            = p + p 1
                            ? < p clen {
                                : i nx # i . cd p
                                ? == nx 10 { = p + p 1 } {}
                            } {}
                            = in_row F
                            = sep_found T
                        } { = p + p 1 }
                    }
                }
            }
            // (A text that ends in a delimiter has one cell more, empty.)
            ? >= p clen { = in_row after_delim } {}
        }

        : i n_cells / - wi row_first_i64 2
        // A blank line is no row, as to the reader; `""` is one, its cell empty.
        : b is_blank & & == n_cells 1 == . fcp + row_first_i64 1 0 != # i . cd pos quote

        ? is_blank {
            // not committed
            = pos p
        } {
            ? first_row {
                ( vec_clear [String] . t headers )
                ( vec_reserve [String] . t headers n_cells )
                : ~ i k 0
                ~ < k n_cells {
                    : i off . fcp + row_first_i64 * k 2
                    : i len . fcp + + row_first_i64 * k 2 1
                    : ~ * u src # *u 0
                    ? >= off 0 {
                        = src # *u + # i cd off
                    } {
                        : i esc_off - 0 + off 1
                        : *u ebh ( vec_data [u] . t escape_buf )
                        = src # *u + # i ebh esc_off
                    }
                    ( vec_push [String] . t headers ( string_from_bytes src len ) )
                    = k + k 1
                }
                // The header's slots stay uncommitted (fc_len has not
                // advanced). Now its column count sizes the body: one
                // pair per column on each of the at most nl_n rows left,
                // and never more cells than the bytes left can hold
                // (each cell but the last ends in a separator byte).
                : i room + - clen p 1
                : ~ i body_cells room
                ? > n_cells 0 {
                    ? <= nl_n / room n_cells { = body_cells * nl_n n_cells } {}
                } {}
                : b _hl ( vec_set_len [i] . t flat_cells fc_len )
                ( vec_reserve [i] . t flat_cells * body_cells 2 )
                = fcp ( vec_data [i] . t flat_cells )
                = fc_cap ( vec_cap [i] . t flat_cells )
                = first_row F
            } {
                = fc_len wi
                ? >= row_w rs_cap {
                    // Past the newline estimate (bare-CR line ends).
                    : b _sl ( vec_set_len [i] . t row_starts row_w )
                    : b _ll ( vec_set_len [i] . t row_lens row_w )
                    ( vec_reserve [i] . t row_starts 1 )
                    ( vec_reserve [i] . t row_lens 1 )
                    = rsp_w ( vec_data [i] . t row_starts )
                    = rlp_w ( vec_data [i] . t row_lens )
                    = rs_cap ( __csv_min ( vec_cap [i] . t row_starts ) ( vec_cap [i] . t row_lens ) )
                } {}
                = . rsp_w row_w row_first_cell
                = . rlp_w row_w n_cells
                // P3b: if a typed-float column is configured, parse
                // its cell inline and push the value into the
                // typed_floats cache. Cells are still HOT in L1 at
                // this point (just finished writing them via fcp),
                // so the parse pays mostly its own compute cost
                // (~30-50 ns/row) and the filter side later skips
                // the per-row strtod entirely.
                : i tf_col . t typed_float_col
                ? >= tf_col 0 {
                    : ~ f tf_v 0.0
                    ? < tf_col n_cells {
                        : i tf_cell_idx + row_first_cell tf_col
                        : i tf_off . fcp * tf_cell_idx 2
                        : i tf_len . fcp + * tf_cell_idx 2 1
                        ? > tf_len 0 {
                            : ~ s tf_src # s 0
                            ? >= tf_off 0
                            { = tf_src # s + # i cd tf_off }
                            { = tf_src # s + # i ( vec_data [u] . t escape_buf ) - 0 + tf_off 1 }
                            = tf_v ( nurl_fast_atof tf_src tf_len )
                        } {}
                    } {}
                    ( vec_push [f] . t typed_floats tf_v )
                } {}
                = row_w + row_w 1
            }
            = pos p
        }
    }

    // Commit the raw counters into the Vecs' len fields.
    : b _r0 ( vec_set_len [i] . t flat_cells fc_len )
    : b _r1 ( vec_set_len [i] . t row_starts row_w )
    : b _r2 ( vec_set_len [i] . t row_lens row_w )
}

// Build a table from a String. Consumes `content`: the table takes the
// buffer over (its cells are views into it), so a caller that wants to
// keep the text passes a copy.
@ csv_table_from_string sink String content → CSVTable {
    ^ ( __csv_table_build content -1 ( csv_dialect_default ) )
}

// The table is built around `content` as a literal, so the buffer moves
// into it; the cells are then parsed in place.
@ __csv_table_build sink String content i typed_float_col CSVDialect dia → CSVTable {
    : CSVTable h @ CSVTable { ( shared_new [CSVTableImpl] @ CSVTableImpl {
            content ( vec_new [String] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] )
            ( vec_new [u] ) ( vec_new [f] ) typed_float_col F
        } ) }
    : *CSVTableImpl t ( __CSVTable_ptr h )
    ( __csv_parse_content t dia )
    ^ h
}

// P3b: load + pre-parse ONE float column in one byte-walk. The parsed
// values land in `t.typed_floats[r]` for body row r; downstream
// filters / aggregates use `csv_table_filter_typed_float_gt` (and
// friends) which read the cache instead of re-parsing per row.
@ csv_table_from_string_typed_f sink String content i typed_float_col → CSVTable {
    ^ ( __csv_table_build content typed_float_col ( csv_dialect_default ) )
}

@ csv_table_load_typed_f s path i typed_float_col → CSVTable {
    : !String IoErr res ( read_file path )
    ?? res {
        F e → { ^ ( __csv_table_failed ) }
        T content → { ^ ( csv_table_from_string_typed_f content typed_float_col ) }
    }
}

@ csv_table_from_string_dialect sink String content CSVDialect dia → CSVTable {
    ^ ( __csv_table_build content -1 dia )
}

// Load a CSV file using the default dialect. Returns an empty table
// that csv_table_ok answers F for on read failure (use file_exists / read_file
// separately for diagnostics).
@ csv_table_load s path → CSVTable {
    : !String IoErr res ( read_file path )
    ?? res {
        F e → { ^ ( __csv_table_failed ) }
        T content → { ^ ( csv_table_from_string content ) }
    }
}

@ csv_table_load_dialect s path CSVDialect dia → CSVTable {
    : !String IoErr res ( read_file path )
    ?? res {
        F e → { ^ ( __csv_table_failed ) }
        T content → { ^ ( csv_table_from_string_dialect content dia ) }
    }
}

// ── Writing ────────────────────────────────────────────────────────

// Does a cell read back as itself without a quote? Not (RFC 4180) if it holds
// the delimiter, the quote, CR or LF, or is empty and `lone` - all of its row: a
// blank line is no row. Every writer here asks this.
@ __csv_plain * u src i len i delim i quote b lone → b {
    ? & lone == len 0 { ^ F } {}
    : ~ i j 0
    ~ < j len {
        : i c # i . src j
        ? | | == c delim == c 10 | == c 13 & == c quote != quote 0 { ^ F } {}
        = j + j 1
    }
    ^ T
}

// Internal: write a single cell to `fh`, quoted if it has to be. Is it there
// to be read back? Not if the dialect has no quote (0) and the cell needs one:
// it is written as it is.
@ __csv_write_cell * v fh * u src i len i delim i quote b lone → b {
    : b plain ( __csv_plain src len delim quote lone )
    ? | plain == quote 0 {
        ( nurl_file_write_range fh # s src len )
        ^ plain
    } {}
    ( nurl_file_write_byte fh quote )
    : ~ i k 0
    : ~ i run_start 0
    ~ < k len {
        : i c # i . src k
        ? == c quote {
            ? > k run_start {
                : *u rp # *u + # i src run_start
                ( nurl_file_write_range fh # s rp - k run_start )
            } {}
            ( nurl_file_write_byte fh quote )
            ( nurl_file_write_byte fh quote )
            = k + k 1
            = run_start k
        } { = k + k 1 }
    }
    ? > len run_start {
        : *u rp # *u + # i src run_start
        ( nurl_file_write_range fh # s rp - len run_start )
    } {}
    ( nurl_file_write_byte fh quote )
    ^ T
}

// Write the table to `path` using `dia`. Returns T on success, F if
// the file could not be opened, not all of it could be written, or a cell
// needs a quote `dia` does not have. A failed table (`csv_table_ok` F) is
// not written: F, and what `path` held stays. Cells are emitted as raw byte ranges
// from `content` (zero-copy) unless RFC 4180 quoting is required.
@ csv_table_write CSVTable t__h s path CSVDialect dia → b {
    ? ( csv_table_ok t__h ) {} { ^ F }
    : *CSVTableImpl t ( __CSVTable_ptr t__h )
    : *v fh ( nurl_file_open path `w` )
    ? == # i fh 0 { ^ F } {}
    : i delim . dia delimiter
    : b crlf . dia crlf_terminator
    : i quote . dia quote_char
    : ~ b held T

    // headers
    : ( Vec String ) hs . t headers
    : i nh ( vec_len [String] hs )
    : *String hp ( vec_data [String] hs )
    : ~ i hi 0
    ~ < hi nh {
        : String h . hp hi
        : *u hsrc # *u ( string_data h )
        : i hlen ( string_len h )
        ? ! ( __csv_write_cell fh hsrc hlen delim quote == nh 1 ) { = held F } {}
        ? < hi - nh 1 { ( nurl_file_write_byte fh delim ) } {}
        = hi + hi 1
    }
    ? crlf { ( nurl_file_write_byte fh 13 ) } {}
    ( nurl_file_write_byte fh 10 )

    : i nr ( __csv_n_rows t )
    : *u cd # *u ( string_data . t content )
    : *u eb ( vec_data [u] . t escape_buf )
    : *i fcp ( vec_data [i] . t flat_cells )
    : *i rsp ( vec_data [i] . t row_starts )
    : *i rlp ( vec_data [i] . t row_lens )
    : ~ i ri 0
    ~ < ri nr {
        : i row_first . rsp ri
        : i row_count . rlp ri
        : ~ i ci 0
        ~ < ci row_count {
            : i cell_idx + row_first ci
            : i off . fcp * cell_idx 2
            : i len . fcp + * cell_idx 2 1
            : ~ * u sp # *u 0
            ? >= off 0 { = sp # *u + # i cd off }
            { = sp # *u + # i eb - 0 + off 1 }
            ? ! ( __csv_write_cell fh sp len delim quote == row_count 1 ) { = held F } {}
            ? < ci - row_count 1 { ( nurl_file_write_byte fh delim ) } {}
            = ci + ci 1
        }
        ? crlf { ( nurl_file_write_byte fh 13 ) } {}
        ( nurl_file_write_byte fh 10 )
        = ri + ri 1
    }
    ^ & == 0 ( nurl_file_close fh ) held
}

// ── Sort / filter / truncate ───────────────────────────────────────
//
// Sort and filter are O(n_rows) in arena-land — they only permute or
// truncate the (row_starts, row_lens) parallel vecs. flat_cells and
// content are never touched, never copied.

// Replace the row index: the old vectors leave the table (dropped here),
// the new ones move in.
@ __csv_set_rows * CSVTableImpl t sink ( Vec i ) starts sink ( Vec i ) lens → v {
    = . t row_starts starts
    = . t row_lens lens
}

// Permute (row_starts, row_lens) in place by `order`.
@ __csv_permute_rows * CSVTableImpl t ( Vec i ) order → v {
    : i n ( vec_len [i] order )
    : ( Vec i ) new_starts ( vec_with_cap [i] n )
    : ( Vec i ) new_lens ( vec_with_cap [i] n )
    : *i rsp ( vec_data [i] . t row_starts )
    : *i rlp ( vec_data [i] . t row_lens )
    : *i op ( vec_data [i] order )
    : ~ i k 0
    ~ < k n {
        : i src . op k
        ( vec_push [i] new_starts . rsp src )
        ( vec_push [i] new_lens . rlp src )
        = k + k 1
    }
    ( __csv_set_rows t new_starts new_lens )
}

// Numeric int sort: 1 parse per row + i64 sort over a permutation.
// Parses cell at `col` as a signed decimal integer; unparseable cells
// compare as 0.
@ csv_table_sort_by_int CSVTable t__h i col b asc → v {
    : *CSVTableImpl t ( __CSVTable_ptr t__h )
    : i n ( __csv_n_rows t )
    ? > n 1 {
        : b ascending asc
        : ( Vec i ) keys ( vec_with_cap [i] n )
        : *u cd # *u ( string_data . t content )
        : *u eb ( vec_data [u] . t escape_buf )
        : *i fcp ( vec_data [i] . t flat_cells )
        : *i rsp ( vec_data [i] . t row_starts )
        : *i rlp ( vec_data [i] . t row_lens )
        : ~ i ri 0
        ~ < ri n {
            : i row_first . rsp ri
            : i row_count . rlp ri
            : ~ i v 0
            ? & >= col 0 < col row_count {
                : i cell_idx + row_first col
                : i off . fcp * cell_idx 2
                : i len . fcp + * cell_idx 2 1
                ? > len 0 {
                    : ~ s src # s 0
                    ? >= off 0 { = src # s + # i cd off }
                    { = src # s + # i eb - 0 + off 1 }
                    = v ( nurl_parse_int_range src len )
                } {}
            } {}
            ( vec_push [i] keys v )
            = ri + ri 1
        }

        : ( Vec i ) order ( vec_iota 0 n )
        : *i kp ( vec_data [i] keys )
        ( sort_by [i] order \ i a i b → i {
            : i ka . kp a
            : i kb . kp b
            : i c ( cmp_int ka kb )
            ? ascending { ^ c } { ^ - 0 c }
        } )

        ( __csv_permute_rows t order )
    } {}
}

// Numeric float sort. Unparseable cells compare as 0.0.
@ csv_table_sort_by_float CSVTable t__h i col b asc → v {
    : *CSVTableImpl t ( __CSVTable_ptr t__h )
    : i n ( __csv_n_rows t )
    ? > n 1 {
        : b ascending asc
        : ( Vec f ) keys ( vec_with_cap [f] n )
        : *u cd # *u ( string_data . t content )
        : *u eb ( vec_data [u] . t escape_buf )
        : *i fcp ( vec_data [i] . t flat_cells )
        : *i rsp ( vec_data [i] . t row_starts )
        : *i rlp ( vec_data [i] . t row_lens )
        : ~ i ri 0
        ~ < ri n {
            : i row_first . rsp ri
            : i row_count . rlp ri
            : ~ f v 0.0
            ? & >= col 0 < col row_count {
                : i cell_idx + row_first col
                : i off . fcp * cell_idx 2
                : i len . fcp + * cell_idx 2 1
                ? > len 0 {
                    : ~ s src # s 0
                    ? >= off 0 { = src # s + # i cd off }
                    { = src # s + # i eb - 0 + off 1 }
                    = v ( nurl_fast_atof src len )
                } {}
            } {}
            ( vec_push [f] keys v )
            = ri + ri 1
        }

        : ( Vec i ) order ( vec_iota 0 n )
        : *f kp ( vec_data [f] keys )
        ( sort_by [i] order \ i a i b → i {
            : f ka . kp a
            : f kb . kp b
            : i c ( cmp_float ka kb )
            ? ascending { ^ c } { ^ - 0 c }
        } )

        ( __csv_permute_rows t order )
    } {}
}

// String sort by raw bytes (memcmp + tiebreak by length). Out-of-range
// cells sort to the end.
@ csv_table_sort_by_string CSVTable t__h i col b asc → v {
    : *CSVTableImpl t ( __CSVTable_ptr t__h )
    : i n ( __csv_n_rows t )
    ? > n 1 {
        : b ascending asc
        // Two parallel arrays: per-row byte pointer + length. Avoids
        // the NUL-terminator dance of a borrowed `s`.
        : ( Vec i ) k_off ( vec_with_cap [i] n )
        : ( Vec i ) k_len ( vec_with_cap [i] n )
        : *u cd # *u ( string_data . t content )
        : *i fcp ( vec_data [i] . t flat_cells )
        : *i rsp ( vec_data [i] . t row_starts )
        : *i rlp ( vec_data [i] . t row_lens )
        : ~ i ri 0
        ~ < ri n {
            : i row_first . rsp ri
            : i row_count . rlp ri
            ? & >= col 0 < col row_count {
                : i cell_idx + row_first col
                ( vec_push [i] k_off . fcp * cell_idx 2 )
                ( vec_push [i] k_len . fcp + * cell_idx 2 1 )
            } {
                ( vec_push [i] k_off 0 )
                ( vec_push [i] k_len -1 )  // -1 = sentinel: sort to end
            }
            = ri + ri 1
        }

        : ( Vec i ) order ( vec_iota 0 n )
        : *i kop ( vec_data [i] k_off )
        : *i klp ( vec_data [i] k_len )
        : *u eb ( vec_data [u] . t escape_buf )
        ( sort_by [i] order \ i a i b → i {
            : i la . klp a
            : i lb . klp b
            // Sentinel handling: missing cells sort to the end.
            : ~ b done F
            : ~ i res 0
            ? < la 0 {
                ? < lb 0 { = res 0 = done T } { = res 1 = done T }
            } {
                ? < lb 0 { = res -1 = done T } {}
            }
            ? done { ^ res } {}
            : i oa . kop a
            : i ob . kop b
            : ~ s pa # s 0
            : ~ s pb # s 0
            ? >= oa 0 { = pa # s + # i cd oa }
            { = pa # s + # i eb - 0 + oa 1 }
            ? >= ob 0 { = pb # s + # i cd ob }
            { = pb # s + # i eb - 0 + ob 1 }
            : i c ( nurl_memcmp_lex pa la pb lb )
            ? ascending { ^ c } { ^ - 0 c }
        } )

        ( __csv_permute_rows t order )
    } {}
}

// Filter in place: keep rows for which `pred` returns T. Predicate
// receives the source table + row index; reads cells via
// csv_table_view / csv_table_view_len.
//
// HOT-PATH PERF NOTE: the predicate is a closure call per row, and each
// cell it reads goes through csv_table_view's bounds checks. For
// million-row filters on one column, the typed filters below
// (csv_table_filter_float_gt, csv_table_filter_str_contains, …) run the
// loop inside this module with the table's data pointers hoisted.
@ csv_table_filter CSVTable t__h ( @ b CSVTable i ) pred → v {
    : *CSVTableImpl t ( __CSVTable_ptr t__h )
    : i n ( __csv_n_rows t )
    : ( Vec i ) new_starts ( vec_new [i] )
    : ( Vec i ) new_lens ( vec_new [i] )
    : ~ i ri 0
    ~ < ri n {
        ? ( pred t__h ri ) {
            // `pred` holds the table and may have changed it (sorted,
            // filtered or truncated it, which replaces the row index): the
            // index is read afresh, and a row it dropped is not kept.
            ? < ri ( __csv_n_rows t ) {
                : *i rsp ( vec_data [i] . t row_starts )
                : *i rlp ( vec_data [i] . t row_lens )
                ( vec_push [i] new_starts . rsp ri )
                ( vec_push [i] new_lens . rlp ri )
            } {}
        } {}
        = ri + ri 1
    }
    ( __csv_set_rows t new_starts new_lens )
}

// ── Typed predicate filters (fast path) ──────────────────────────
//
// `csv_table_filter` (above) takes a NURL closure, dispatches it per
// row, and each cell access pays a per-row arena indirection. For a
// 1 M-row table that's ~150 ms even with all the hot data cached.
//
// `csv_table_filter_float_gt` / `csv_table_filter_str_contains`
// inline the narrowing inner loop in NURL. With runtime LTO the
// per-cell FFI calls (`nurl_fast_atof`, `nurl_byte_substr`) inline
// into LLVM IR — the inner loop is competitive with hand-written C
// once LLVM-O2 hoists the cached pointers.
//
// Each operates on ONE column. Chain them: the second call sees
// only the survivors of the first (row_starts/row_lens are narrowed
// in place; the underlying arena content / flat_cells stay intact).
//
// Both are no-ops when `col` is out of range. Negative cell offsets
// (`""`-escaped cells in `escape_buf`) are honoured.

@ csv_table_filter_float_gt CSVTable t__h i col f threshold → v {
    : *CSVTableImpl t ( __CSVTable_ptr t__h )
    : i n ( __csv_n_rows t )
    ? > n 0 {
        : *u cd # *u ( string_data . t content )
        : *u eb ( vec_data [u] . t escape_buf )
        : *i fcp ( vec_data [i] . t flat_cells )
        : *i rsp ( vec_data [i] . t row_starts )
        : *i rlp ( vec_data [i] . t row_lens )
        : ~ i w 0
        : ~ i r 0
        ~ < r n {
            : i row_first . rsp r
            : i row_count . rlp r
            : ~ b keep F
            ? & >= col 0 < col row_count {
                : i cell_idx + row_first col
                : i off . fcp * cell_idx 2
                : i len . fcp + * cell_idx 2 1
                ? > len 0 {
                    : ~ s src # s 0
                    ? >= off 0 { = src # s + # i cd off }
                    { = src # s + # i eb - 0 + off 1 }
                    : f v ( nurl_fast_atof src len )
                    ? > v threshold { = keep T } {}
                } {}
            } {}
            ? keep {
                = . rsp w row_first
                = . rlp w row_count
                = w + w 1
            } {}
            = r + r 1
        }
        : b _a ( vec_set_len [i] . t row_starts w )
        : b _b ( vec_set_len [i] . t row_lens w )
    } {}
}

// Combined predicate: `col_f > threshold` AND `col_s contains needle`.
// Single in-place pass with row-level short-circuit — rows that fail
// the float check skip the substring scan entirely. Saves ~30-40 ms
// on the 1 M-row × 8-col compare/test_data.csv bench (where 85 % of
// rows fail the float check) vs chaining two separate filter helpers.
@ csv_table_filter_float_gt_and_str_contains CSVTable t__h i col_f f threshold i col_s s needle → v {
    : *CSVTableImpl t ( __CSVTable_ptr t__h )
    : i n ( __csv_n_rows t )
    ? > n 0 {
        : i nlen ( nurl_str_len needle )
        : *u cd # *u ( string_data . t content )
        : *u eb ( vec_data [u] . t escape_buf )
        : *i fcp ( vec_data [i] . t flat_cells )
        : *i rsp ( vec_data [i] . t row_starts )
        : *i rlp ( vec_data [i] . t row_lens )
        : ~ i w 0
        : ~ i r 0
        ~ < r n {
            : i row_first . rsp r
            : i row_count . rlp r
            : ~ b keep F
            ? & & >= col_f 0 < col_f row_count & >= col_s 0 < col_s row_count {
                : i cf_idx + row_first col_f
                : i fo . fcp * cf_idx 2
                : i fl . fcp + * cf_idx 2 1
                ? > fl 0 {
                    : ~ s fsrc # s 0
                    ? >= fo 0 { = fsrc # s + # i cd fo }
                    { = fsrc # s + # i eb - 0 + fo 1 }
                    : f fv ( nurl_fast_atof fsrc fl )
                    ? > fv threshold {
                        : i cs_idx + row_first col_s
                        : i so . fcp * cs_idx 2
                        : i sl . fcp + * cs_idx 2 1
                        ? >= sl nlen {
                            : ~ s ssrc # s 0
                            ? >= so 0 { = ssrc # s + # i cd so }
                            { = ssrc # s + # i eb - 0 + so 1 }
                            : i hit ( nurl_byte_substr ssrc sl needle nlen )
                            ? >= hit 0 { = keep T } {}
                        } {}
                    } {}
                } {}
            } {}
            ? keep {
                = . rsp w row_first
                = . rlp w row_count
                = w + w 1
            } {}
            = r + r 1
        }
        : b _a ( vec_set_len [i] . t row_starts w )
        : b _b ( vec_set_len [i] . t row_lens w )
    } {}
}

// P3b: filter using the pre-parsed typed_floats cache. Skips the
// per-row strtod entirely — values were parsed once during load.
// Must run BEFORE any other filter on the same table: it consumes
// the cache (after this call, typed_floats / typed_float_col are
// cleared, since the row-index alignment with row_starts is gone
// once row_starts is narrowed). Subsequent filters chain via
// row_starts/row_lens narrowing as usual.
@ csv_table_filter_typed_float_gt CSVTable t__h f threshold → v {
    : *CSVTableImpl t ( __CSVTable_ptr t__h )
    : i n ( __csv_n_rows t )
    ? > n 0 {
        : i tf_n ( vec_len [f] . t typed_floats )
        ? == tf_n n {
            : *f tfp ( vec_data [f] . t typed_floats )
            : *i rsp ( vec_data [i] . t row_starts )
            : *i rlp ( vec_data [i] . t row_lens )
            : ~ i w 0
            : ~ i r 0
            ~ < r n {
                : f v . tfp r
                ? > v threshold {
                    = . rsp w . rsp r
                    = . rlp w . rlp r
                    = w + w 1
                } {}
                = r + r 1
            }
            : b _a ( vec_set_len [i] . t row_starts w )
            : b _b ( vec_set_len [i] . t row_lens w )
        } {}
        // Clear the cache — row_starts no longer aligns with
        // typed_floats whether or not we ran the narrow path
        // (mismatched cache size means a prior filter already
        // broke alignment; cleared run means it's now consumed).
        = . t typed_floats ( vec_new [f] )
        = . t typed_float_col - 0 1
    } {}
}

@ csv_table_filter_str_contains CSVTable t__h i col s needle → v {
    : *CSVTableImpl t ( __CSVTable_ptr t__h )
    : i n ( __csv_n_rows t )
    ? > n 0 {
        : i nlen ( nurl_str_len needle )
        : *u cd # *u ( string_data . t content )
        : *u eb ( vec_data [u] . t escape_buf )
        : *i fcp ( vec_data [i] . t flat_cells )
        : *i rsp ( vec_data [i] . t row_starts )
        : *i rlp ( vec_data [i] . t row_lens )
        : ~ i w 0
        : ~ i r 0
        ~ < r n {
            : i row_first . rsp r
            : i row_count . rlp r
            : ~ b keep F
            ? & >= col 0 < col row_count {
                : i cell_idx + row_first col
                : i off . fcp * cell_idx 2
                : i len . fcp + * cell_idx 2 1
                ? >= len nlen {
                    : ~ s src # s 0
                    ? >= off 0 { = src # s + # i cd off }
                    { = src # s + # i eb - 0 + off 1 }
                    : i hit ( nurl_byte_substr src len needle nlen )
                    ? >= hit 0 { = keep T } {}
                } {}
            } {}
            ? keep {
                = . rsp w row_first
                = . rlp w row_count
                = w + w 1
            } {}
            = r + r 1
        }
        : b _a ( vec_set_len [i] . t row_starts w )
        : b _b ( vec_set_len [i] . t row_lens w )
    } {}
}

// In-place truncate to first `n` rows.
@ csv_table_truncate CSVTable t__h i n → v {
    : *CSVTableImpl t ( __CSVTable_ptr t__h )
    : i nr ( __csv_n_rows t )
    : ~ i keep n
    ? < keep 0 { = keep 0 } {}
    ? < keep nr {
        : b _a ( vec_set_len [i] . t row_starts keep )
        : b _b ( vec_set_len [i] . t row_lens keep )
    } {}
}

// ── Find / count ───────────────────────────────────────────────────

// First row whose cell at `col` matches `target` byte-for-byte. None
// if no match.
@ csv_table_find_first CSVTable t__h i col s target → ?i {
    : *CSVTableImpl t ( __CSVTable_ptr t__h )
    : i nr ( __csv_n_rows t )
    : i tlen ( nurl_str_len target )
    : *u cd # *u ( string_data . t content )
    : *u eb ( vec_data [u] . t escape_buf )
    : *i fcp ( vec_data [i] . t flat_cells )
    : *i rsp ( vec_data [i] . t row_starts )
    : *i rlp ( vec_data [i] . t row_lens )
    : ~ i ri 0
    ~ < ri nr {
        : i row_first . rsp ri
        : i row_count . rlp ri
        ? & >= col 0 < col row_count {
            : i cell_idx + row_first col
            : i off . fcp * cell_idx 2
            : i len . fcp + * cell_idx 2 1
            ? == len tlen {
                : ~ s sp # s 0
                ? >= off 0 { = sp # s + # i cd off }
                { = sp # s + # i eb - 0 + off 1 }
                ? == ( nurl_memcmp_lex sp len target tlen ) 0 {
                    ^ @ ?i { T ri }
                } {}
            } {}
        } {}
        = ri + ri 1
    }
    ^ @ ?i { F 0 }
}

// All row indices whose cell at `col` matches `target`. Caller frees
// the returned Vec.
@ csv_table_find_all CSVTable t__h i col s target → ( Vec i ) {
    : *CSVTableImpl t ( __CSVTable_ptr t__h )
    : ( Vec i ) out ( vec_new [i] )
    : i nr ( __csv_n_rows t )
    : i tlen ( nurl_str_len target )
    : *u cd # *u ( string_data . t content )
    : *u eb ( vec_data [u] . t escape_buf )
    : *i fcp ( vec_data [i] . t flat_cells )
    : *i rsp ( vec_data [i] . t row_starts )
    : *i rlp ( vec_data [i] . t row_lens )
    : ~ i ri 0
    ~ < ri nr {
        : i row_first . rsp ri
        : i row_count . rlp ri
        ? & >= col 0 < col row_count {
            : i cell_idx + row_first col
            : i off . fcp * cell_idx 2
            : i len . fcp + * cell_idx 2 1
            ? == len tlen {
                : ~ s sp # s 0
                ? >= off 0 { = sp # s + # i cd off }
                { = sp # s + # i eb - 0 + off 1 }
                ? == ( nurl_memcmp_lex sp len target tlen ) 0 {
                    ( vec_push [i] out ri )
                } {}
            } {}
        } {}
        = ri + ri 1
    }
    ^ out
}

// Count rows whose cell at `col` equals `target`.
@ csv_table_count_where CSVTable t__h i col s target → i {
    : *CSVTableImpl t ( __CSVTable_ptr t__h )
    : ~ i count 0
    : i nr ( __csv_n_rows t )
    : i tlen ( nurl_str_len target )
    : *u cd # *u ( string_data . t content )
    : *u eb ( vec_data [u] . t escape_buf )
    : *i fcp ( vec_data [i] . t flat_cells )
    : *i rsp ( vec_data [i] . t row_starts )
    : *i rlp ( vec_data [i] . t row_lens )
    : ~ i ri 0
    ~ < ri nr {
        : i row_first . rsp ri
        : i row_count . rlp ri
        ? & >= col 0 < col row_count {
            : i cell_idx + row_first col
            : i off . fcp * cell_idx 2
            : i len . fcp + * cell_idx 2 1
            ? == len tlen {
                : ~ s sp # s 0
                ? >= off 0 { = sp # s + # i cd off }
                { = sp # s + # i eb - 0 + off 1 }
                ? == ( nurl_memcmp_lex sp len target tlen ) 0 {
                    = count + count 1
                } {}
            } {}
        } {}
        = ri + ri 1
    }
    ^ count
}

// ── Project ────────────────────────────────────────────────────────

// New CSVTable containing only the columns named in `cols` (in the
// given order). Missing column names are skipped; with none left it is no
// table (`csv_table_ok` answers F). Cells are
// materialized into a fresh content buffer via the writer + parser —
// O(n_rows × n_selected_cols) bytes copied.
@ csv_table_select_cols CSVTable src__h ( Vec String ) cols → CSVTable {
    : *CSVTableImpl src ( __CSVTable_ptr src__h )
    : i ncols ( vec_len [String] cols )
    : ( Vec i ) idx ( vec_with_cap [i] ncols )
    : *String cp ( vec_data [String] cols )
    : ~ i ci 0
    ~ < ci ncols {
        : String name . cp ci
        : ?i col_opt ( __csv_col_index src ( string_data name ) )
        ?? col_opt {
            T col → ( vec_push [i] idx col )
            F → {}
        }
        = ci + ci 1
    }
    : i nidx ( vec_len [i] idx )
    // (rows of no cells cannot be told from none: no table)
    ? == nidx 0 { ^ ( __csv_table_failed ) } {}
    : *i ip ( vec_data [i] idx )

    // Emit a new CSV (header + body) using the default dialect, then
    // parse it back into a fresh table. This reuses the writer's
    // RFC 4180 quoting and the arena parser — straightforward and
    // correct, at the cost of one full byte copy.
    : String buf ( string_new )
    : CSVDialect dia ( csv_dialect_default )
    : i delim . dia delimiter
    : i quote . dia quote_char

    // headers
    : ( Vec String ) hs . src headers
    : ~ i hi 0
    ~ < hi nidx {
        : i sc . ip hi
        : ?String h_opt ( vec_get [String] hs sc )
        ?? h_opt {
            T h → ( __csv_buf_write_cell buf ( string_data h ) ( string_len h ) delim quote == nidx 1 )
            F → {}
        }
        ? < hi - nidx 1 { ( string_push_char buf delim ) } {}
        = hi + hi 1
    }
    ( string_push_char buf 10 )

    : i nr ( __csv_n_rows src )
    : *u cd # *u ( string_data . src content )
    : *u eb ( vec_data [u] . src escape_buf )
    : *i fcp ( vec_data [i] . src flat_cells )
    : *i rsp ( vec_data [i] . src row_starts )
    : *i rlp ( vec_data [i] . src row_lens )
    : ~ i ri 0
    ~ < ri nr {
        : i row_first . rsp ri
        : i row_count . rlp ri
        : ~ i j 0
        ~ < j nidx {
            : i sc . ip j
            ? & >= sc 0 < sc row_count {
                : i cell_idx + row_first sc
                : i off . fcp * cell_idx 2
                : i len . fcp + * cell_idx 2 1
                : ~ * u sp # *u 0
                ? >= off 0 { = sp # *u + # i cd off }
                { = sp # *u + # i eb - 0 + off 1 }
                ( __csv_buf_write_cell buf # s sp len delim quote == nidx 1 )
            } { ( __csv_buf_write_cell buf `` 0 delim quote == nidx 1 ) }
            ? < j - nidx 1 { ( string_push_char buf delim ) } {}
            = j + j 1
        }
        ( string_push_char buf 10 )
        = ri + ri 1
    }

    ^ ( csv_table_from_string buf )
}

// Internal: append one cell to a String, as __csv_write_cell writes one to
// a FILE*.
@ __csv_buf_write_cell String out s data i len i delim i quote b lone → v {
    : *u src # *u data
    ? | == quote 0 ( __csv_plain src len delim quote lone ) { ( __csv_buf_push_range out data len ) ^ } {}
    ( string_push_char out quote )
    : ~ i k 0
    ~ < k len {
        : i c # i . src k
        ? == c quote { ( string_push_char out quote ) } {}
        ( string_push_char out c )
        = k + k 1
    }
    ( string_push_char out quote )
}

@ __csv_buf_push_range String out s data i len → v {
    : *u src # *u data
    : ~ i k 0
    ~ < k len {
        ( string_push_char out # i . src k )
        = k + k 1
    }
}

// ── High-level row-collection API ──────────────────────────────────
//
// `csv_parse` / `csv_write` operate on `Vec[Vec[String]]` (per-row
// nested vectors). Distinct from CSVTable's arena layout — useful
// when you want to mutate cells in place or pass row vectors around
// independently. Backed by CSVReader / CSVWriter internals.

// Parse the whole content into a nested vector of rows.
@ csv_parse String content → !( Vec ( Vec String ) ) ParseErr {
    : ( Vec ( Vec String ) ) rows ( vec_new [( Vec String )] )
    : CSVReader r ( csv_reader_new content )
    : ~ b done F
    ~ ! done {
        : ?( Vec String ) row_opt ( csv_reader_next r )
        ?? row_opt {
            T row → ( vec_push [( Vec String )] rows row )
            F → { = done T }
        }
    }
    ^ @ !( Vec ( Vec String ) ) ParseErr { T rows }
}

@ csv_parse_dialect String content CSVDialect dia → !( Vec ( Vec String ) ) ParseErr {
    : ( Vec ( Vec String ) ) rows ( vec_new [( Vec String )] )
    : CSVReader r ( csv_reader_new_dialect content dia )
    : ~ b done F
    ~ ! done {
        : ?( Vec String ) row_opt ( csv_reader_next r )
        ?? row_opt {
            T row → ( vec_push [( Vec String )] rows row )
            F → { = done T }
        }
    }
    ^ @ !( Vec ( Vec String ) ) ParseErr { T rows }
}

// Write a nested vector of rows into a single CSV String. (With a dialect that
// has no quote, a cell that needs one is written as it is: csv_dialect_unquoted.)
@ csv_write ( Vec ( Vec String ) ) rows → String {
    ^ ( csv_write_dialect rows ( csv_dialect_default ) )
}

@ csv_write_dialect ( Vec ( Vec String ) ) rows CSVDialect dia → String {
    : String out ( string_new )
    : i delim . dia delimiter
    : i quote . dia quote_char
    : b crlf . dia crlf_terminator

    : i nr ( vec_len [( Vec String )] rows )
    : ~ i i 0
    ~ < i nr {
        : ?( Vec String ) row_opt ( vec_get [( Vec String )] rows i )
        ?? row_opt {
            T row → {
                : i nc ( vec_len [String] row )
                : ~ i j 0
                ~ < j nc {
                    : String cell ( vec_at [String] row j )
                    ( __csv_buf_write_cell out ( string_data cell ) ( string_len cell ) delim quote == nc 1 )
                    ? < j - nc 1 { ( string_push_char out delim ) } {}
                    = j + j 1
                }
                ? crlf { ( string_push_str out `\r\n` ) } { ( string_push_char out 10 ) }
            }
            F → {}
        }
        = i + i 1
    }
    ^ out
}
