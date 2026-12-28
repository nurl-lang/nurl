// tests/golden.nu — disassemble every word of tests/ground_truth.txt with
// a64_disasm and diff the text against the llvm-objdump output in the same
// file. Whitespace is normalised (tabs and space runs collapse to one
// space) and llvm's extras are stripped: `// =…` value comments and
// `<symbol>` annotations. Exit 0 only when every line matches.
//
//   golden [path to ground_truth.txt]     (default tests/ground_truth.txt)

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/fmt.nu`
$ `stdlib/ext/env.nu`
$ `../src/a64.nu`

: Line { i ok i pc i word String text }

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
            ( println_fmt1 `golden: cannot read {}` ( string_data path ) )
            ( nurl_exit 1 )
            ^ ( string_new )
        }
    }
}

// normalise a text for comparison: cut llvm's `// …` comment and `<sym>`
// annotation, tabs and space runs collapse to one space, ends trimmed
@ norm String s → String {
    : ~ String t ( string_clone s )
    : i c1 ( nurl_str_find ( string_data t ) `//` )
    : i c2 ( nurl_str_find ( string_data t ) ` <` )
    : ~ i cut ( string_len t )
    ? >= c1 0 { ? < c1 cut { = cut c1 } {} } {}
    ? >= c2 0 { ? < c2 cut { = cut c2 } {} } {}
    ? < cut ( string_len t ) { = t ( string_substr t 0 cut ) } {}
    : String o ( string_new )
    : ~ b insp F
    : ~ i k 0
    ~ < k ( string_len t ) {
        : i ch ( string_get t k )
        ? | == ch 9 == ch 32 {
            ? ! insp { ( string_push_char o 32 ) = insp T } {}
        } {
            = insp F
            ( string_push_char o ch )
        }
        = k + k 1
    }
    ^ ( string_trim o )
}

// an llvm-objdump line: `   0: 91001420 \tadd\tx0, x1, #0x5` — the offset,
// the word, and the raw text after it; ok=0 for headers and blank lines
@ parse_line String line → Line {
    : String t ( string_trim line )
    : i n ( string_len t )
    ? == n 0 { ^ @ Line { 0 0 0 ( string_new ) } } {}
    : ~ i colon -1
    : ~ i k 0
    ~ < k n {
        ? == ( string_get t k ) 58 { = colon k break } {}
        = k + k 1
    }
    ? < colon 1 { ^ @ Line { 0 0 0 ( string_new ) } } {}
    : ~ i pc 0
    : ~ i j 0
    ~ < j colon {
        : i v ( hexval ( string_get t j ) )
        ? < v 0 { ^ @ Line { 0 0 0 ( string_new ) } } {}
        = pc | << pc 4 v
        = j + j 1
    }
    = k + colon 1
    ~ < k n {
        : i ch ( string_get t k )
        ? | == ch 32 == ch 9 { = k + k 1 } { break }
    }
    ? < - n k 8 { ^ @ Line { 0 0 0 ( string_new ) } } {}
    : ~ i w 0
    : ~ i c 0
    ~ < c 8 {
        : i v ( hexval ( string_get t + k c ) )
        ? < v 0 { ^ @ Line { 0 0 0 ( string_new ) } } {}
        = w | << w 4 v
        = c + c 1
    }
    ? < + k 8 n {
        : i ch ( string_get t + k 8 )
        ? & != ch 32 != ch 9 { ^ @ Line { 0 0 0 ( string_new ) } } {}
    } {}
    = k + k 8
    ~ < k n {
        : i ch ( string_get t k )
        ? | == ch 32 == ch 9 { = k + k 1 } { break }
    }
    ^ @ Line { 1 pc w ( string_substr t k - n k ) }
}

@ main → i {
    : ( Vec String ) argv ( env_args_list )
    : ~ String path ( string_from `tests/ground_truth.txt` )
    ? > ( vec_len [String] argv ) 1 { = path ( string_clone ( vec_at [String] argv 1 ) ) } {}
    : String text ( read_text path )
    : ~ i total 0
    : ~ i fails 0
    : ( Vec String ) lines ( string_split text `\n` )
    ~ line lines {
        : Line l ( parse_line line )
        ? == . l ok 0 { continue } {}
        = total + total 1
        : String want ( norm . l text )
        : String got ( norm ( a64_disasm . l word . l pc ) )
        ? ( string_eq want got ) {
            ( println_fmt2 `PASS {} {}` ( string_data ( hexstr . l word ) ) ( string_data got ) )
        } {
            = fails + fails 1
            ( println_fmt3 `FAIL {}: want [{}] got [{}]` ( string_data ( hexstr . l word ) ) ( string_data want ) ( string_data got ) )
        }
    }
    ( println_fmt2 `golden: {} words, {} failures` ( nurl_str_int total ) ( nurl_str_int fails ) )
    ? & == fails 0 > total 0 { ^ 0 } { ^ 1 }
}
