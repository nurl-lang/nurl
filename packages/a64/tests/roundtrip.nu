// tests/roundtrip.nu — decode every word of tests/ground_truth.txt (raw
// llvm-objdump output), re-encode it from the extracted fields, and check
// the word comes back bit-identical; then check every one of the table's
// rows is reachable: a word constructed from its match bits and fields
// decodes back to it and round-trips. Exit 0 only when everything passes.
//
//   roundtrip [path to ground_truth.txt]     (default tests/ground_truth.txt)

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/fmt.nu`
$ `stdlib/ext/env.nu`
$ `../src/a64.nu`

@ hexval i ch → i {
    ? & >= ch 48 <= ch 57 { ^ - ch 48 } {}
    ? & >= ch 97 <= ch 102 { ^ - ch 87 } {}
    ? & >= ch 65 <= ch 70 { ^ - ch 55 } {}
    ^ -1
}

@ hexstr i v → String {
    : String o ( string_new )
    ( string_push_str o `0x` )
    : ~ i k 15
    : ~ b started F
    ~ >= k 0 {
        : i d & >> v * k 4 15
        ? | started != d 0 {
            ( string_push_char o ? < d 10 + 48 d + 87 d )
            = started T
        } {}
        = k - k 1
    }
    ? ! started { ( string_push_char o 48 ) } {}
    ^ o
}

@ read_text String path → String {
    ?? ( read_file ( string_data path ) ) {
        T t → { ^ t }
        F e → {
            ( println_fmt1 `roundtrip: cannot read {}` ( string_data path ) )
            ( nurl_exit 1 )
            ^ ( string_new )
        }
    }
}

// The instruction word of an llvm-objdump line — `   0: 91001420 \tadd\t…` —
// or -1 when the line carries none (headers, labels, blank lines).
@ parse_word String line → i {
    : String t ( string_trim line )
    : i n ( string_len t )
    ? == n 0 { ^ -1 } {}
    : ~ i colon -1
    : ~ i k 0
    ~ < k n {
        ? == ( string_get t k ) 58 { = colon k break } {}
        = k + k 1
    }
    ? < colon 1 { ^ -1 } {}
    : ~ i j 0
    ~ < j colon {
        ? < ( hexval ( string_get t j ) ) 0 { ^ -1 } {}
        = j + j 1
    }
    = k + colon 1
    ~ < k n {
        : i ch ( string_get t k )
        ? | == ch 32 == ch 9 { = k + k 1 } { break }
    }
    ? < - n k 8 { ^ -1 } {}
    : ~ i w 0
    : ~ i c 0
    ~ < c 8 {
        : i v ( hexval ( string_get t + k c ) )
        ? < v 0 { ^ -1 } {}
        = w | << w 4 v
        = c + c 1
    }
    ? < + k 8 n {
        : i ch ( string_get t + k 8 )
        ? & != ch 32 != ch 9 { ^ -1 } {}
    } {}
    ^ w
}

// Decode `word`, re-encode it from the extracted fields, and compare.
// Prints a FAIL line with the details on a mismatch; returns the verdict.
@ roundtrip1 i word s tag → b {
    : i op ( a64_decode word )
    ? == op -1 {
        ( println_fmt2 `FAIL {} {}: decodes to -1` tag ( string_data ( hexstr word ) ) )
        ^ F
    } {}
    : i rd ( a64_rd word )
    : i rn ( a64_rn word )
    : i rm ( a64_rm word )
    : i ra ( a64_ra word )
    : i csh ( a64_op_cshift op )
    : ~ i c 0
    ? >= csh 0 { = c & >> word csh 15 } {}
    : i fmt ( a64_op_immfmt op )
    : ~ i imm 0
    ? != fmt 0 { = imm ( a64_imm_extract fmt word ) } {}
    : i back ( a64_encode op rd rn rm ra c imm )
    ? != back word {
        ( println_fmt4 `FAIL {} {}: op {} re-encodes as {}` tag ( string_data ( hexstr word ) ) ( nurl_str_int op ) ( string_data ( hexstr back ) ) )
        ^ F
    } {}
    ^ T
}

@ main → i {
    : ( Vec String ) argv ( env_args_list )
    : ~ String path ( string_from `tests/ground_truth.txt` )
    ? > ( vec_len [String] argv ) 1 { = path ( string_clone ( vec_at [String] argv 1 ) ) } {}
    : String text ( read_text path )
    : ~ i total 0
    : ~ i fails 0
    // every word of the ground truth: decode, re-encode, compare
    : ( Vec String ) lines ( string_split text `\n` )
    ~ line lines {
        : i w ( parse_word line )
        ? < w 0 { continue } {}
        = total + total 1
        ? ( roundtrip1 w `gt` ) {
            ( println_fmt2 `PASS {} {}` ( string_data ( hexstr w ) ) ( a64_op_name ( a64_decode w ) ) )
        } { = fails + fails 1 }
    }
    // every row reachable: a word built from its match bits and fields
    // must decode back to it and round-trip
    : ~ i op 0
    ~ < op OP_COUNT {
        : i match ( a64_op_match op )
        : s name ( a64_op_name op )
        ? != ( a64_decode match ) op {
            = fails + fails 1
            ( println_fmt3 `FAIL reach {}: match word {} decodes to {}` name ( string_data ( hexstr match ) ) ( nurl_str_int ( a64_decode match ) ) )
        } {}
        ? ! ( roundtrip1 match `reach` ) { = fails + fails 1 } {}
        : i fields ( a64_op_fields op )
        : ~ i w match
        ? & fields 1 { = w | w 5 } {}
        ? & fields 2 { = w | w << 6 5 } {}
        ? & fields 4 { = w | w << 7 16 } {}
        ? & fields 8 { = w | w << 8 10 } {}
        : i csh ( a64_op_cshift op )
        ? >= csh 0 { = w | w << 9 csh } {}
        : i fmt ( a64_op_immfmt op )
        ? != fmt 0 { = w | w ( a64_imm_insert fmt 5 ) } {}
        ? != ( a64_decode w ) op {
            = fails + fails 1
            ( println_fmt3 `FAIL reach {}: field word {} decodes to {}` name ( string_data ( hexstr w ) ) ( nurl_str_int ( a64_decode w ) ) )
        } {}
        ? ! ( roundtrip1 w `reach` ) { = fails + fails 1 } {}
        // and with every bit the row leaves open set at random
        : ~ i r + * op 0x9E3779B1 0x7F4A7C15
        : ~ i k 0
        ~ < k 64 {
            = r & + * r 1103515245 12345 0xFFFFFFFFFFFF
            : i open & ^^ ( a64_op_mask op ) 0xFFFFFFFF >> r 8
            : i x | match & open 0xFFFFFFFF
            ? != ( a64_decode x ) op {
                = fails + fails 1
                ( println_fmt2 `FAIL reach {}: {} decodes to another` name ( string_data ( hexstr x ) ) )
            } {}
            ? ! ( roundtrip1 x `random` ) { = fails + fails 1 } {}
            : String text ( a64_disasm x 4096 )
            = k + k 1
        }
        = op + op 1
    }
    ( println_fmt3 `roundtrip: {} ground-truth words, {} ops reachable, {} failures` ( nurl_str_int total ) ( nurl_str_int OP_COUNT ) ( nurl_str_int fails ) )
    ? & == fails 0 > total 0 { ^ 0 } { ^ 1 }
}
