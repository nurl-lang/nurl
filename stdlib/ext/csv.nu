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
//   cells       — a word a cell, row behind row: its place in `content` and its
//                 length; a place below 0 is one in `plain`
//   starts      — which cell is the first of row r
//   width       — how many each row has, or `lens` where they differ
//   plain       — the quoted cells that had a doubled quote, with one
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
// The text is gone through 64 bytes at a time, a bit for each byte. Between an
// odd quote and the next one a delimiter or a line's end is text like any other;
// with those bits taken off, each cell reaches to the next bit, and what a row's
// cells hold does not decide a branch. That is how a quote is read which begins
// or ends a cell, or stands doubled in one that is quoted. At the first that does
// neither, and behind the last line's end, the text goes on mark by mark
// (__csv_row_by_mark), as csv_reader_next reads it.

: CSVRows {
    CSVScan scan
    ( Vec i ) cells  // of the row: their places and lengths; a place below 0: in `plain`, from -place - 1 on
    ( Vec u ) plain  // the cells of the row that had a doubled quote
}

: CSVScan {
    ( Slice u ) text
    i at  // where the next row begins
    i block  // the 64 bytes whose bits are at hand…
    u64 marks  // …the ends of cells among them that are not passed yet
    u64 twice  // …the doubled quotes
    u64 before  // of the byte before the next 64: 1 it ends a cell, 2 a quote, 4 a CR; 8 in quotes
    b by_mark
    i delim
    i quote  // or -1
    i n  // cells in the row
}

@ csv_rows ( Slice u ) text CSVDialect dia → CSVRows {
    ^ @ CSVRows { ( __csv_scan text dia ) ( vec_zeroed [i] 256 ) ( vec_new [u] ) }
}

@ __csv_scan ( Slice u ) text CSVDialect dia → CSVScan {
    : i delim . dia delimiter
    : i quote ? == . dia quote_char 0 -1 . dia quote_char
    : b odd | | == delim quote | == delim 10 == delim 13 | == quote 10 == quote 13
    ^ @ CSVScan { text 0 -64 0 0 1 odd delim quote 0 }
}

inline @ __csv_marks16 v128 x v128 delim v128 quote → u64 {
    ^ | | ( nurl_v128_eqmask8 x delim ) ( nurl_v128_eqmask8 x quote )
    | ( nurl_v128_eqmask8 x ( nurl_v128_bcast8 10 ) ) ( nurl_v128_eqmask8 x ( nurl_v128_bcast8 13 ) )
}

// The marks of the 64 bytes from `at` on; none past the end.
@ __csv_marks ( Slice u ) text i at i delim i quote → u64 {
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
@ __csv_mark inout CSVScan r → i {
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
@ csv_rows_next inout CSVRows r → b {
    ( vec_clear [u] . r plain )
    ^ ( __csv_row . r scan . r cells . r plain )
}

// Which of the 64 bytes in `low` and `high` are `c`.
inline @ __csv_bits v256 low v256 high i c → u64 {
    : v256 want ( nurl_v256_bcast8 c )
    ^ | # u64 ( nurl_v256_eqmask8 low want ) << # u64 ( nurl_v256_eqmask8 high want ) 32
}

// The 32 bytes from `at` on, zeros past the end.
inline @ __csv_load ( Slice u ) text i at → v256 {
    ? <= at - ( slice_len [u] text ) 32 { ^ ( slice_v256 text at ) } {}
    ^ ( nurl_v256_join128 ( slice_v128_padded text at ) ( slice_v128_padded text + at 16 ) )
}

// Each bit the parity of the bits up to it.
inline @ __csv_parity u64 q → u64 {
    : ~ u64 x q
    = x ^^ x << x 1
    = x ^^ x << x 2
    = x ^^ x << x 4
    = x ^^ x << x 8
    = x ^^ x << x 16
    ^ ^^ x << x 32
}

// …its cells from `first` on.
simd @ __csv_row inout CSVScan r ( Vec i ) index ( Vec u ) plain → b {
    // (Where there are no registers of 32 bytes, by mark is the faster way.)
    ? | . r by_mark == ( nurl_cpu_x86_v3 ) 0 { ^ ( __csv_row_by_mark r index plain ) } {}
    : ( Slice u ) text . r text
    : i n ( slice_len [u] text )
    : i delim . r delim
    : i quote . r quote
    : ~ i block . r block
    : ~ u64 marks . r marks
    : ~ u64 twice . r twice
    : ~ u64 before . r before
    : ~ i from . r at
    : ~ ( Slice i ) cells ( slice_from_vec [i] index )
    ~ < from n {
        : i start from
        : ~ i cell 0
        : ~ u64 odd 0
        : ~ u64 doubled 0
        : ~ b more T
        ~ more {
            ~ & == marks 0 < + block 64 n {
                = doubled | doubled twice
                = block + block 64
                : v256 low ( __csv_load text block )
                : v256 high ( __csv_load text + block 32 )
                // (No quote and no CR, and none that matters behind them: most blocks.)
                ? & < before 2 == | ( __csv_bits low high ? < quote 0 13 quote ) ( __csv_bits low high 13 ) 0 {
                    = marks | ( __csv_bits low high delim ) ( __csv_bits low high 10 )
                    = twice 0
                    = before >> marks 63
                } {
                    : u64 q ? < quote 0 0 ( __csv_bits low high quote )
                    : u64 within ^^ ( __csv_parity q ) - 0 & >> before 3 1
                    : u64 cr & ( __csv_bits low high 13 ) ^^ within -1
                    : u64 lf & ( __csv_bits low high 10 ) ^^ within -1
                    : u64 ends | | cr lf & ( __csv_bits low high delim ) ^^ within -1
                    : u64 opens & q within
                    : u64 behind_quote | << q 1 & >> before 1 1
                    // (A quote that begins no cell and stands behind none, or text behind
                    // one that ended a cell.)
                    = odd | odd | & opens ^^ | | << ends 1 & before 1 behind_quote -1 & behind_quote ^^ | | ends q within -1
                    = twice & opens behind_quote
                    // (The LF of a CR LF is passed with that.)
                    = marks & ends ^^ & lf | << cr 1 & >> before 2 1 -1
                    = before | | >> ends 63 << >> q 63 1 | << >> cr 63 2 << >> within 63 3
                }
                // (Room for all the cells that can end among these bytes.)
                ? > + * 2 cell 130 ( slice_len [i] cells ) {
                    ( vec_resize_zeroed [i] index + * 2 cell 512 )
                    = cells ( slice_from_vec [i] index )
                } {}
            }
            // (Behind the last line's end there may be a quote that never closes.)
            : i end ? == marks 0 n + block # i ( nurl_ctz marks )
            ? | == marks 0 != odd 0 { = . r at start ^ ( __csv_row_odd r index plain ) } {}
            : i quoted # i == ( slice_byte text from ) quote
            : ( Slice i ) pair ( slice_window [i] cells * 2 cell 2 )
            ( slice_put [i] pair 0 + from quoted )
            ( slice_put [i] pair 1 - - end from * 2 quoted )
            = cell + cell 1
            = marks & marks - marks 1
            = more == ( slice_byte text end ) delim
            = from + end 1
        }
        ? != odd 0 { = . r at start ^ ( __csv_row_odd r index plain ) } {}
        : u64 passed - << # u64 1 - - from 1 block 1
        = doubled | doubled & twice passed
        = twice & twice ^^ passed -1
        ? & < from n == ( slice_byte text from ) 10 {
            = from + from # i == ( slice_byte text - from 1 ) 13
        } {}
        ? != doubled 0 { ( __csv_undouble r index plain cell ) } {}
        // (A blank line: one cell, empty and not quoted.)
        ? & & == cell 1 == ( slice_at [i] cells 1 ) 0 == ( slice_at [i] cells 0 ) start {} {
            = . r at from
            = . r block block
            = . r marks marks
            = . r twice twice
            = . r before before
            = . r n cell
            ^ T
        }
    }
    = . r at n
    = . r n 0
    ^ F
}

// The row that begins at `at`, and all behind it, mark by mark.
@ __csv_row_odd inout CSVScan r ( Vec i ) index ( Vec u ) plain → b {
    = . r by_mark T
    : i skip & . r at 63
    = . r block - . r at skip
    = . r marks & ( __csv_marks . r text . r block . r delim . r quote ) << # u64 -1 skip
    ^ ( __csv_row_by_mark r index plain )
}

// Those of the row's `n` cells that have a doubled quote, to `plain` with one for
// it.
@ __csv_undouble inout CSVScan r ( Vec i ) index ( Vec u ) plain i n → v {
    : ( Slice u ) text . r text
    : ~ i k 0
    ~ < k n {
        : i place ( vec_at [i] index * 2 k )
        : i end + place ( vec_at [i] index + * 2 k 1 )
        ? & > place 0 == ( slice_byte text - place 1 ) . r quote {
            : i before ( vec_len [u] plain )
            : ~ i done place
            : ~ i at ( _slice_index_byte text place end . r quote )
            ~ < at end {
                ( bytes_extend_slice plain ( slice_window [u] text done - + at 1 done ) )
                = done + at 2
                = at ( _slice_index_byte text done end . r quote )
            }
            ? > done place {
                ( bytes_extend_slice plain ( slice_window [u] text done - end done ) )
                ( vec_put [i] index * 2 k - - 0 before 1 )
                ( vec_put [i] index + * 2 k 1 - ( vec_len [u] plain ) before )
            } {}
        } {}
        = k + k 1
    }
}

@ __csv_row_by_mark inout CSVScan r ( Vec i ) index ( Vec u ) plain → b {
    : ( Slice u ) text . r text
    : i n ( slice_len [u] text )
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
                = end ( __csv_quoted r plain from )
                ? < . r n 0 {
                    // (what `plain` took of it)
                    = place . r n
                    = len + + ( vec_len [u] plain ) . r n 1
                } { = len - . r n + from 1 }
            } {
                = end ( __csv_mark r )
                ~ & < end n == ( slice_byte text end ) . r quote { = end ( __csv_mark r ) }
                = len - end from
            }
            ? > + * 2 cell 2 ( vec_len [i] index ) { ( vec_resize_zeroed [i] index + * 2 cell 512 ) } {}
            ( vec_put [i] index * 2 cell place )
            ( vec_put [i] index + * 2 cell 1 len )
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
        ? & & == cell 1 == ( vec_at [i] index 1 ) 0 != ( slice_byte text first ) . r quote {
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
@ __csv_quoted inout CSVScan r ( Vec u ) plain i from → i {
    : ( Slice u ) text . r text
    : i n ( slice_len [u] text )
    : i before ( vec_len [u] plain )
    : ~ b doubled F
    : ~ i done + from 1  // up to here `plain` has it
    : ~ i at ( __csv_mark r )  // the opening one
    ~ T {
        = at ( __csv_mark r )
        ? >= at n { break } {}
        ? != ( slice_byte text at ) . r quote { continue } {}
        ? != ( slice_byte text + at 1 ) . r quote { break } {}
        : i _second ( __csv_mark r )
        ( bytes_extend_slice plain ( slice_window [u] text done - + at 1 done ) )
        = doubled T
        = done + at 2
    }
    ? doubled {
        ? < done at { ( bytes_extend_slice plain ( slice_window [u] text done - at done ) ) } {}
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
@ csv_rows_len CSVRows r → i { ^ . . r scan n }

// The row's cell `k`, as a view: of the text, or of the CSVRows where a doubled
// quote had to be made one. The empty view past the last.
@ csv_rows_cell CSVRows r i k → ( Slice u ) { ^ ( __csv_cell . r scan . r cells . r plain k ) }

@ __csv_cell CSVScan r ( Vec i ) index ( Vec u ) plain i k → ( Slice u ) {
    ? >= # u64 k # u64 . r n { ^ ( slice_empty [u] ) } {}
    : i place ( vec_at [i] index * 2 k )
    : i len ( vec_at [i] index + * 2 k 1 )
    ? >= place 0 { ^ ( slice_window [u] . r text place len ) } {}
    ^ ( slice_window [u] ( slice_from_vec [u] plain ) - - 0 place 1 len )
}

// ── CSVTable: arena-backed bulk container ──────────────────────────

: CSVTableImpl {
    String content
    ( Vec String ) headers
    // A cell in a word: its place, and its length in the low 24 bits. A place
    // below 0 is in `plain`, from -place - 1 on. Of a cell of 16 MiB or more, those
    // bits all set, the place is one in `long`, where the two stand in full.
    ( Vec i ) cells
    ( Vec i ) long
    ( Vec i ) starts  // the first cell of row r
    i width  // the cells of each row; -1: rows differ, and `lens` has them
    ( Vec i ) lens
    ( Vec u ) plain
    // The column that a `*_typed_f` load was told is one of floats, parsed as
    // the rows were found; -1: none was.
    ( Vec f ) typed_floats
    i typed_float_col
    b failed  // a failed csv_table_load*: empty, csv_table_ok F
}

: i CSV_LONG 16777215  // the length bits of a cell whose length is in `long`

// A table as views of what it holds: what every accessor and filter reads.
: CSVLook {
    ( Slice u ) text
    ( Slice u ) plain
    ( Slice i ) cells
    ( Slice i ) long
    ( Slice i ) starts
    ( Slice i ) lens
    i width
}

// A CSVTable is a handle on its state in an rcbox (stdlib/core/rcbox.nu):
// every copy is the same state, and the last owner releases it.
: CSVTable { ( Shared CSVTableImpl ) ctl }

@ CSVTable_share CSVTable h → CSVTable { ^ @ CSVTable { ( shared_clone [CSVTableImpl] . h ctl ) } }

@ CSVTable_drop sink CSVTable h → v {}

@ __CSVTable_ptr CSVTable h → *CSVTableImpl { ^ ( shared_ptr [CSVTableImpl] . h ctl ) }

@ csv_table_new → CSVTable {
    ^ @ CSVTable { ( shared_new [CSVTableImpl] @ CSVTableImpl {
            ( string_new ) ( vec_new [String] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) 0 ( vec_new [i] )
            ( vec_new [u] ) ( vec_new [f] ) -1 F
        } ) }
}

// What a failed `csv_table_load*` returns: a table of no rows (so every
// accessor reads it as one) that csv_table_ok answers F for.
@ __csv_table_failed → CSVTable {
    ^ @ CSVTable { ( shared_new [CSVTableImpl] @ CSVTableImpl {
            ( string_new ) ( vec_new [String] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) 0 ( vec_new [i] )
            ( vec_new [u] ) ( vec_new [f] ) -1 T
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

@ csv_table_n_rows CSVTable t → i { ^ ( slice_len [i] . ( __csv_look t ) starts ) }

@ csv_table_n_cols CSVTable t__h → i {
    : *CSVTableImpl t ( __CSVTable_ptr t__h )
    ^ ( vec_len [String] . t headers )
}

@ csv_table_n_cells_in_row CSVTable t i row → i { ^ ( __csv_width ( __csv_look t ) row ) }

// The views are of the table: they are read out of the handle, not through a
// pointer bound first, so the borrow checker holds them to `h` (a view ends where
// the table is released, as a Vec's does).
@ __csv_look CSVTable h → CSVLook {
    : CSVTableImpl t . ( __CSVTable_ptr h ) 0
    ^ @ CSVLook {
        ( string_bytes . t content ) ( slice_from_vec [u] . t plain ) ( slice_from_vec [i] . t cells ) ( slice_from_vec [i] . t long )
        ( slice_from_vec [i] . t starts ) ( slice_from_vec [i] . t lens ) . t width
    }
}

// How many cells the row has; 0 for one that is not there.
inline @ __csv_width CSVLook t i row → i {
    ? >= # u64 row # u64 ( slice_len [i] . t starts ) { ^ 0 } {}
    ? >= . t width 0 { ^ . t width } {}
    ^ ( slice_at [i] . t lens row )
}

inline @ __csv_has CSVLook t i row i col → b { ^ < # u64 col # u64 ( __csv_width t row ) }

// The cell at (row, col), the empty view where there is none.
inline @ __csv_at CSVLook t i row i col → ( Slice u ) {
    ? ! ( __csv_has t row col ) { ^ ( slice_empty [u] ) } {}
    : i cell ( slice_at [i] . t cells + ( slice_at [i] . t starts row ) col )
    : i place >> cell 24
    : i len & cell CSV_LONG
    ? & >= place 0 != len CSV_LONG { ^ ( slice_window [u] . t text place len ) } {}
    ^ ( __csv_at_odd t place len )
}

@ __csv_at_odd CSVLook t i cell_place i cell_len → ( Slice u ) {
    : ~ i place cell_place
    : ~ i len cell_len
    ? == len CSV_LONG {
        = len ( slice_at [i] . t long + place 1 )
        = place ( slice_at [i] . t long place )
    } {}
    ? >= place 0 { ^ ( slice_window [u] . t text place len ) } {}
    ^ ( slice_window [u] . t plain - - 0 place 1 len )
}

// Borrowed view of (row, col): the cell's bytes and their length (a cell
// is not NUL-terminated, so a plain `s` of it read on past its end). The
// empty view when (row, col) is out of range. Nothing is copied: a cell lies in
// the text, or, where it had a doubled quote, in `plain`.
@ csv_table_view CSVTable h i row i col → ( Slice u ) {
    // Most cells are of a table whose rows are all as wide, and lie in its text.
    : CSVTableImpl t . ( __CSVTable_ptr h ) 0
    : ( Slice i ) starts ( slice_from_vec [i] . t starts )
    ? & < # u64 row # u64 ( slice_len [i] starts ) < # u64 col # u64 . t width {
        ? >= . t width 0 {
            : i cell ( slice_at [i] ( slice_from_vec [i] . t cells ) + ( slice_at [i] starts row ) col )
            : i len & cell CSV_LONG
            ? & >= cell 0 != len CSV_LONG { ^ ( slice_window [u] ( string_bytes . t content ) >> cell 24 len ) } {}
        } {}
    } {}
    ^ ( __csv_view_odd h row col )
}

@ __csv_view_odd CSVTable h i row i col → ( Slice u ) { ^ ( __csv_at ( __csv_look h ) row col ) }

@ csv_table_view_len CSVTable t i row i col → i { ^ ( slice_len [u] ( csv_table_view t row col ) ) }

// Owned String copy of (row, col), one per call (the caller's).
@ csv_table_get CSVTable t i row i col → ?String {
    ? >= # u64 col # u64 ( csv_table_n_cells_in_row t row ) { ^ @ ?String { F # String 0 } } {}
    ^ @ ?String { T ( __csv_text ( csv_table_view t row col ) ) }
}

@ __csv_text ( Slice u ) v → String { ^ ( string_from_slice v 0 ( slice_len [u] v ) ) }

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
@ csv_table_get_by_name CSVTable t i row s name → ?String {
    ?? ( csv_table_col_index t name ) {
        T col → { ^ ( csv_table_get t row col ) }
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

@ csv_table_extract_col_i64 CSVTable h i col → ( Vec i ) {
    : CSVLook t ( __csv_look h )
    : i n ( slice_len [i] . t starts )
    : ( Vec i ) out ( vec_with_cap [i] n )
    : ~ i r 0
    ~ < r n { ( vec_push [i] out ( slice_parse_int ( __csv_at t r col ) ) ) = r + r 1 }
    ^ out
}

@ csv_table_extract_col_f64 CSVTable h i col → ( Vec f ) {
    : CSVLook t ( __csv_look h )
    : i n ( slice_len [i] . t starts )
    : ( Vec f ) out ( vec_with_cap [f] n )
    : ~ i r 0
    ~ < r n { ( vec_push [f] out ( slice_parse_float ( __csv_at t r col ) ) ) = r + r 1 }
    ^ out
}

// ── Parsing ────────────────────────────────────────────────────────
//
// The rows as a CSVRows has them, but all of their cells kept, one row's behind
// the other's. The table is built around `content` as a literal, so the buffer
// moves into it: the cells are places in it.
@ __csv_table_build sink String content i typed_float_col CSVDialect dia → CSVTable {
    : ( Vec String ) headers ( vec_new [String] )
    : ( Vec i ) long ( vec_new [i] )
    : ( Vec i ) lens ( vec_new [i] )
    : ( Vec u ) plain ( vec_new [u] )
    : ( Vec i ) index ( vec_zeroed [i] 256 )
    : ~ CSVScan scan ( __csv_scan ( string_bytes content ) dia )
    : ~ i width 0
    : ~ i rows 0
    : ~ i most 0
    ? ( __csv_row scan index plain ) {
        = width . scan n
        ( vec_reserve [String] headers width )
        : ~ i k 0
        ~ < k width {
            ( vec_push [String] headers ( __csv_text ( __csv_cell scan index plain k ) ) )
            = k + k 1
        }
        // Every row but the last ends in a line's end, so there are no more than
        // those; as many cells in each as the header has, and in all no more than
        // the bytes that are left hold. (A text that has more after all, of bare CRs
        // or of longer rows, grows past it.)
        = rows + ( slice_count_byte . scan text 10 ) 1
        : i room + - ( string_len content ) . scan at 1
        = most ? > width / room rows room * rows width
    } {}
    : ( Vec i ) cells ( vec_with_cap [i] + most 1024 )
    : ( Vec i ) starts ( vec_with_cap [i] rows )
    : ( Vec f ) floats ( vec_with_cap [f] ? >= typed_float_col 0 rows 0 )
    : ~ i total 0
    ~ ( __csv_row scan index plain ) {
        : i n . scan n
        // (The first row that is not as long as those before it.)
        ? & >= width 0 != n width {
            ? == total 0 { = width n } {
                ( vec_reserve [i] lens rows )
                ~ < ( vec_len [i] lens ) ( vec_len [i] starts ) { ( vec_push [i] lens width ) }
                = width -1
            }
        } {}
        ? < width 0 { ( vec_push [i] lens n ) } {}
        ( vec_push [i] starts total )
        ? > + total n ( vec_len [i] cells ) { ( vec_resize_zeroed [i] cells + + total n 512 ) } {}
        : ( Slice i ) from ( slice_window [i] ( slice_from_vec [i] index ) 0 * 2 n )
        : ( Slice i ) to ( slice_window [i] ( slice_from_vec [i] cells ) total n )
        : ~ i k 0
        ~ < k n {
            : i place ( slice_at [i] from * 2 k )
            : i len ( slice_at [i] from + * 2 k 1 )
            ? < len CSV_LONG { ( slice_put [i] to k | << place 24 len ) } {
                ( slice_put [i] to k | << ( vec_len [i] long ) 24 CSV_LONG )
                ( vec_push [i] long place )
                ( vec_push [i] long len )
            }
            = k + k 1
        }
        // (Read while its bytes are at hand: a filter by the column need not go
        // to the text again.)
        ? >= typed_float_col 0 { ( vec_push [f] floats ( slice_parse_float ( __csv_cell scan index plain typed_float_col ) ) ) } {}
        = total + total n
    }
    ( vec_truncate [i] cells total )
    ^ @ CSVTable { ( shared_new [CSVTableImpl] @ CSVTableImpl {
            content headers cells long starts width lens plain floats typed_float_col F
        } ) }
}

// Build a table from a String. Consumes `content`: the table takes the
// buffer over (its cells are views into it), so a caller that wants to
// keep the text passes a copy.
@ csv_table_from_string sink String content → CSVTable {
    ^ ( __csv_table_build content -1 ( csv_dialect_default ) )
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

    : CSVLook look ( __csv_look t__h )
    : i nr ( slice_len [i] . look starts )
    : ~ i ri 0
    ~ < ri nr {
        : i n ( __csv_width look ri )
        : ~ i ci 0
        ~ < ci n {
            : ( Slice u ) cell ( __csv_at look ri ci )
            ? ! ( __csv_write_cell fh ( slice_data [u] cell ) ( slice_len [u] cell ) delim quote == n 1 ) { = held F } {}
            ? < ci - n 1 { ( nurl_file_write_byte fh delim ) } {}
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
// Sort and filter put the rows' beginnings in another order or drop some of
// them: the cells and the text stay as they are, and nothing of them is copied.

// Row `from` moved to place `to`, not behind it.
inline @ __csv_keep CSVLook t i to i from → v {
    ( slice_put [i] . t starts to ( slice_at [i] . t starts from ) )
    ? < . t width 0 { ( slice_put [i] . t lens to ( slice_at [i] . t lens from ) ) } {}
}

// The first `n` rows stay.
@ __csv_cut CSVTable h i n → v {
    : *CSVTableImpl t ( __CSVTable_ptr h )
    ( vec_truncate [i] . t starts n )
    ? < . t width 0 { ( vec_truncate [i] . t lens n ) } {}
}

// The rows are those that `rows` names, in its order.
@ __csv_take_rows CSVTable h ( Vec i ) rows → v {
    : CSVLook t ( __csv_look h )
    : i n ( vec_len [i] rows )
    : ( Vec i ) starts ( vec_with_cap [i] n )
    : ( Vec i ) lens ( vec_with_cap [i] ? < . t width 0 n 0 )
    : ~ i k 0
    ~ < k n {
        : i r ( vec_at [i] rows k )
        ( vec_push [i] starts ( slice_at [i] . t starts r ) )
        ? < . t width 0 { ( vec_push [i] lens ( slice_at [i] . t lens r ) ) } {}
        = k + k 1
    }
    ( __csv_set_rows ( __CSVTable_ptr h ) starts lens )
}

// The old row index leaves the table (dropped here), the new one moves in.
@ __csv_set_rows * CSVTableImpl t sink ( Vec i ) starts sink ( Vec i ) lens → v {
    = . t starts starts
    = . t lens lens
}

// Numeric int sort: each cell is parsed once. Parses cell at `col` as a signed
// decimal integer; unparseable cells compare as 0.
@ csv_table_sort_by_int CSVTable h i col b asc → v {
    : ( Vec i ) keys ( csv_table_extract_col_i64 h col )
    : ( Vec i ) order ( vec_iota 0 ( vec_len [i] keys ) )
    ( sort_by [i] order \ i a i b → i {
        : i c ( cmp_int ( vec_at [i] keys a ) ( vec_at [i] keys b ) )
        ? asc { ^ c } { ^ - 0 c }
    } )
    ( __csv_take_rows h order )
}

// Numeric float sort. Unparseable cells compare as 0.0.
@ csv_table_sort_by_float CSVTable h i col b asc → v {
    : ( Vec f ) keys ( csv_table_extract_col_f64 h col )
    : ( Vec i ) order ( vec_iota 0 ( vec_len [f] keys ) )
    ( sort_by [i] order \ i a i b → i {
        : i c ( cmp_float ( vec_at [f] keys a ) ( vec_at [f] keys b ) )
        ? asc { ^ c } { ^ - 0 c }
    } )
    ( __csv_take_rows h order )
}

// String sort by raw bytes (memcmp + tiebreak by length). Rows that have no
// such cell go to the end.
@ csv_table_sort_by_string CSVTable h i col b asc → v {
    : CSVLook t ( __csv_look h )
    : i n ( slice_len [i] . t starts )
    : ( Vec i ) order ( vec_with_cap [i] n )
    : ( Vec i ) without ( vec_new [i] )
    : ( Vec ( Slice u ) ) keys ( vec_with_cap [( Slice u )] n )
    : ~ i r 0
    ~ < r n {
        ( vec_push [( Slice u )] keys ( __csv_at t r col ) )
        ( vec_push [i] ? ( __csv_has t r col ) order without r )
        = r + r 1
    }
    ( sort_by [i] order \ i a i b → i {
        : i c ( slice_bytes_cmp ( vec_at [( Slice u )] keys a ) ( vec_at [( Slice u )] keys b ) )
        ? asc { ^ c } { ^ - 0 c }
    } )
    ( vec_extend [i] order without )
    ( __csv_take_rows h order )
}

// Filter in place: keep rows for which `pred` returns T. Predicate
// receives the source table + row index; reads cells via
// csv_table_view / csv_table_view_len. (The typed filters below read one
// column and make no call for each row.)
@ csv_table_filter CSVTable h ( @ b CSVTable i ) pred → v {
    : i n ( csv_table_n_rows h )
    : ( Vec i ) kept ( vec_new [i] )
    : ~ i r 0
    ~ < r n {
        // `pred` holds the table and may have dropped rows of it: one that is
        // gone is not kept.
        ? & ( pred h r ) < r ( csv_table_n_rows h ) { ( vec_push [i] kept r ) } {}
        = r + r 1
    }
    ( __csv_take_rows h kept )
}

// ── Typed predicate filters ────────────────────────────────────────
//
// Each reads ONE column and keeps the rows it answers T for, in place. Chain
// them: the second goes through what the first left. A row that has no such cell
// is not kept.

@ csv_table_filter_float_gt CSVTable h i col f threshold → v {
    : ~ i kept 0
    {
        : CSVLook t ( __csv_look h )
        : i n ( slice_len [i] . t starts )
        : ~ i r 0
        ~ < r n {
            : ( Slice u ) v ( __csv_at t r col )
            ? & > ( slice_len [u] v ) 0 > ( slice_parse_float v ) threshold { ( __csv_keep t kept r ) = kept + kept 1 } {}
            = r + r 1
        }
    }
    ( __csv_cut h kept )
}

// `col_f > threshold` AND `col_s contains needle` in one pass: a row that fails
// the first is not searched for the second.
@ csv_table_filter_float_gt_and_str_contains CSVTable h i col_f f threshold i col_s s needle → v {
    : ( Slice u ) want ( slice_of_str needle )
    : ~ i kept 0
    {
        : CSVLook t ( __csv_look h )
        : i n ( slice_len [i] . t starts )
        : ~ i r 0
        ~ < r n {
            : ( Slice u ) v ( __csv_at t r col_f )
            ? & & > ( slice_len [u] v ) 0 > ( slice_parse_float v ) threshold ( __csv_holds t r col_s want ) {
                ( __csv_keep t kept r )
                = kept + kept 1
            } {}
            = r + r 1
        }
    }
    ( __csv_cut h kept )
}

// Is there such a cell, with `want` in it?
@ __csv_holds CSVLook t i row i col ( Slice u ) want → b {
    ? ! ( __csv_has t row col ) { ^ F } {}
    ^ >= ( slice_find_bytes ( __csv_at t row col ) 0 want ) 0
}

// The column of floats that a `*_typed_f` load parsed, as the filter: no cell is
// read. It has to be the first filter of the table, and uses that column up: the
// rows are no longer those it was read from. (Behind another filter the lengths
// differ, and every row stays.)
@ csv_table_filter_typed_float_gt CSVTable h f threshold → v {
    : i n ( csv_table_n_rows h )
    ? == n 0 { ^ } {}
    : ( Vec f ) floats ( csv_table_typed_floats h )
    ? == ( vec_len [f] floats ) n {
        : ~ i kept 0
        {
            : CSVLook t ( __csv_look h )
            : ~ i r 0
            ~ < r n {
                ? > ( vec_at [f] floats r ) threshold { ( __csv_keep t kept r ) = kept + kept 1 } {}
                = r + r 1
            }
        }
        ( __csv_cut h kept )
    } {}
    : *CSVTableImpl t ( __CSVTable_ptr h )
    = . t typed_floats ( vec_new [f] )
    = . t typed_float_col -1
}

@ csv_table_filter_str_contains CSVTable h i col s needle → v {
    : ( Slice u ) want ( slice_of_str needle )
    : ~ i kept 0
    {
        : CSVLook t ( __csv_look h )
        : i n ( slice_len [i] . t starts )
        : ~ i r 0
        ~ < r n {
            ? ( __csv_holds t r col want ) { ( __csv_keep t kept r ) = kept + kept 1 } {}
            = r + r 1
        }
    }
    ( __csv_cut h kept )
}

// In-place truncate to first `n` rows.
@ csv_table_truncate CSVTable h i n → v { ( __csv_cut h ? < n 0 0 n ) }

// ── Find / count ───────────────────────────────────────────────────

// The first row from `from` on whose cell at `col` is `want`, or -1.
@ __csv_next_with CSVLook t i from i col ( Slice u ) want → i {
    : i n ( slice_len [i] . t starts )
    : ~ i r from
    ~ < r n {
        ? & ( slice_bytes_eq ( __csv_at t r col ) want ) ( __csv_has t r col ) { ^ r } {}
        = r + r 1
    }
    ^ -1
}

// First row whose cell at `col` matches `target` byte-for-byte. None
// if no match.
@ csv_table_find_first CSVTable h i col s target → ?i {
    : i r ( __csv_next_with ( __csv_look h ) 0 col ( slice_of_str target ) )
    ? < r 0 { ^ @ ?i { F 0 } } {}
    ^ @ ?i { T r }
}

// Every row whose cell at `col` equals `target`.
@ csv_table_find_all CSVTable h i col s target → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : ( Slice u ) want ( slice_of_str target )
    : CSVLook t ( __csv_look h )
    : ~ i r ( __csv_next_with t 0 col want )
    ~ >= r 0 {
        ( vec_push [i] out r )
        = r ( __csv_next_with t + r 1 col want )
    }
    ^ out
}

// Count rows whose cell at `col` equals `target`.
@ csv_table_count_where CSVTable h i col s target → i {
    : ( Slice u ) want ( slice_of_str target )
    : CSVLook t ( __csv_look h )
    : ~ i count 0
    : ~ i r ( __csv_next_with t 0 col want )
    ~ >= r 0 {
        = count + count 1
        = r ( __csv_next_with t + r 1 col want )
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

    : CSVLook look ( __csv_look src__h )
    : i nr ( slice_len [i] . look starts )
    : ~ i ri 0
    ~ < ri nr {
        : ~ i j 0
        ~ < j nidx {
            : ( Slice u ) cell ( __csv_at look ri . ip j )
            ( __csv_buf_write_cell buf # s ( slice_data [u] cell ) ( slice_len [u] cell ) delim quote == nidx 1 )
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
