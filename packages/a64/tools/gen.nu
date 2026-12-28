// tools/gen.nu — writes src/gen/ from the instruction table isa/a64.isa.
//
//   gen <package root>            write the files
//   gen <package root> --check    exit 1 when a file is not what the table says
//
// The table format is documented at the top of isa/a64.isa and in
// docs/ISA_TABLE.md. Nothing under src/gen/ is written by hand. The
// generator also verifies the table itself: every pattern is 32 bits,
// register and condition fields sit at their regular A64 positions, each
// immediate format's i bits sit at one place in every row that names it
// and number exactly the format's bits, row names map to distinct OP_
// constants, and — so the flat decode chain is unambiguous — no two rows'
// mask/match agree on their shared fixed bits (a word could then decode
// to two operations).

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/ext/env.nu`

// An immediate format: which bit of the immediate each `i` of a pattern is.
: Imm { String name b signed ( Vec i ) bits i hi }

// A row of the table. dlo/nlo/mlo/alo/clo are the low bit of each register
// or condition field, -1 when the pattern has no such field.
: Row {
    String name
    String pat  // the pattern without its underscores, 32 chars, MSB first
    String imm  // immediate format name, empty for none
    String ops  // disassembly operands
    String cls  // class and parameters
    i mask
    i match
    i dlo
    i nlo
    i mlo
    i alo
    i clo
}

: Isa { ( Vec Imm ) imms ( Vec Row ) rows }

@ die s a s c → v { ( nurl_eprint ( nurl_str_cat4 `gen: ` a c `\n` ) ) ( nurl_exit 1 ) }

@ words String t → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : ( Vec String ) parts ( string_split t ` ` )
    ~ w parts { ? > ( string_len w ) 0 { ( vec_push [String] out ( string_clone w ) ) } {} }
    ^ out
}

@ num String t → i {
    ?? ( string_to_int t ) {
        T n → { ^ n }
        F e → { ( die `not a number: ` ( string_data t ) ) ^ 0 }
    }
}

// `12,10:5` → the bit numbers, in the order the pattern names them
@ parse_bits String t → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : ( Vec String ) parts ( string_split t `,` )
    ~ part parts {
        : ( Vec String ) ab ( string_split part `:` )
        : i hi ( num ( vec_at [String] ab 0 ) )
        : i lo ? == ( vec_len [String] ab ) 2 ( num ( vec_at [String] ab 1 ) ) hi
        : ~ i k hi
        ~ >= k lo { ( vec_push [i] out k ) = k - k 1 }
    }
    ^ out
}

@ parse_imm String line → Imm {
    : ( Vec String ) w ( words line )
    ? < ( vec_len [String] w ) 4 { ( die `an imm line needs a name, a sign and bits: ` ( string_data line ) ) } {}
    : ( Vec i ) bits ( parse_bits ( vec_at [String] w 3 ) )
    : ~ i hi 0
    ~ x bits { ? > x hi { = hi x } {} }
    ^ @ Imm { ( string_clone ( vec_at [String] w 1 ) ) ( string_eq ( vec_at [String] w 2 ) ( string_from `s` ) ) bits hi }
}

@ field ( Vec String ) c i k → String {
    ? >= k ( vec_len [String] c ) { ^ ( string_new ) } {}
    ^ ( string_trim ( vec_at [String] c k ) )
}

// how many of a pattern's bits are the letter ch
@ count_ch String pat i ch → i {
    : ~ i n 0
    : ~ i k 0
    ~ < k ( string_len pat ) { ? == ( string_get pat k ) ch { = n + n 1 } {} = k + k 1 }
    ^ n
}

// the lowest bit number that holds the letter ch, -1 when none does
@ low_ch String pat i ch → i {
    : i n ( string_len pat )
    : ~ i k - n 1
    ~ >= k 0 { ? == ( string_get pat k ) ch { ^ - - n 1 k } {} = k - k 1 }
    ^ -1
}

// a pattern character: a fixed bit, a field letter, or an ignored bit
@ pat_char_ok i ch → b {
    : b ok ?? ch {
        48 → T  // 0
        49 → T  // 1
        100 → T  // d
        110 → T  // n
        109 → T  // m
        97 → T  // a
        99 → T  // c
        105 → T  // i
        46 → T  // .
        _ → F
    }
    ^ ok
}

// The field letter ch must occupy exactly [lo, lo+width) in a pattern that
// has it: A64's register fields are regular, and src/gen/imm.nu's fixed
// accessors a64_rd/a64_rn/a64_rm/a64_ra rely on it.
@ check_field String name String pat i ch i lo i width → v {
    : i at ( low_ch pat ch )
    ? < at 0 { ^ v } {}
    ? != ( count_ch pat ch ) width { ( die `a field has the wrong width in ` ( string_data name ) ) ^ v } {}
    : i n ( string_len pat )
    : ~ i p lo
    ~ < p + lo width {
        ? != ( string_get pat - - n 1 p ) ch { ( die `a field is not at its regular place in ` ( string_data name ) ) ^ v } {}
        = p + p 1
    }
}

@ parse_row String line → Row {
    // a row's last column may be empty: keep its separator
    : ( Vec String ) c ( string_split ( string_concat line ( string_from ` ` ) ) ` | ` )
    ? != ( vec_len [String] c ) 5 { ( die `a row needs 5 columns: ` ( string_data line ) ) } {}
    : String name ( field c 0 )
    : String pat ( string_replace ( field c 1 ) `_` `` )
    : i n ( string_len pat )
    ? != n 32 { ( die `a pattern has 32 bits: ` ( string_data line ) ) } {}
    : ~ i mask 0
    : ~ i match 0
    : ~ i k 0
    ~ < k n {
        : i ch ( string_get pat k )
        ? ! ( pat_char_ok ch ) { ( die `a pattern has an unknown character: ` ( string_data line ) ) } {}
        : i bit << 1 - - n 1 k
        ? | == ch 48 == ch 49 { = mask | mask bit } {}
        ? == ch 49 { = match | match bit } {}
        = k + k 1
    }
    // the register and condition fields sit at their regular A64 places
    ( check_field name pat 100 0 5 )  // d  Rd/Rt   4:0
    ( check_field name pat 110 5 5 )  // n  Rn      9:5
    ( check_field name pat 109 16 5 )  // m  Rm      20:16
    ( check_field name pat 97 10 5 )  // a  Ra/Rt2  14:10
    : i clo ( low_ch pat 99 )
    ? >= clo 0 {
        ? & != clo 0 != clo 12 { ( die `a condition field is at 3:0 or 15:12 in ` ( string_data name ) ) } {}
        ( check_field name pat 99 clo 4 )
    } {}
    : ~ String imm ( field c 2 )
    ? ( string_eq imm ( string_from `-` ) ) { = imm ( string_new ) } {}
    ^ @ Row { name pat imm ( field c 3 ) ( field c 4 ) mask match ( low_ch pat 100 ) ( low_ch pat 110 ) ( low_ch pat 109 ) ( low_ch pat 97 ) clo }
}

@ read_text String path → String {
    ?? ( read_file ( string_data path ) ) {
        T t → { ^ t }
        F e → { ( die `cannot read ` ( string_data path ) ) ^ ( string_new ) }
    }
}

@ load_table inout Isa isa String text → v {
    : ( Vec String ) lines ( string_split text `\n` )
    ~ line lines {
        : String t ( string_trim line )
        ? | == ( string_len t ) 0 ( string_starts_with t `#` ) { continue } {}
        ? ( string_starts_with t `imm ` ) { ( vec_push [Imm] . isa imms ( parse_imm t ) ) continue } {}
        ? ( string_contains t `|` ) { ( vec_push [Row] . isa rows ( parse_row line ) ) continue } {}
    }
}

@ find_imm Isa isa String name → i {
    : ~ i k 0
    ~ < k ( vec_len [Imm] . isa imms ) {
        ? ( string_eq . ( vec_at [Imm] . isa imms k ) name name ) { ^ k } {}
        = k + k 1
    }
    ( die `no immediate format named ` ( string_data name ) )
    ^ 0
}

// A row that names no format but leaves bits open gets one of its own, called
// BITS_ and the places of those bits, so that the encoder loses none of them:
// the immediate is the bits side by side, the topmost first.
@ own_formats inout Isa isa → v {
    : ~ i k 0
    ~ < k ( vec_len [Row] . isa rows ) {
        : Row r ( vec_at [Row] . isa rows k )
        : i open ( count_ch . r pat 105 )
        ? & == ( string_len . r imm ) 0 > open 0 {
            : ~ i places 0
            : ( Vec i ) bits ( vec_new [i] )
            : ~ i j 0
            ~ < j 32 {
                ? == ( string_get . r pat j ) 105 {
                    = places | places << 1 - 31 j
                    ( vec_push [i] bits - - open 1 ( vec_len [i] bits ) )
                } {}
                = j + j 1
            }
            : String hex ( string_new )
            ( puth hex places )
            : String name ( string_replace hex `0x` `BITS_` )
            : ~ b known F
            ~ m . isa imms { ? ( string_eq . m name name ) { = known T } {} }
            ? ! known { ( vec_push [Imm] . isa imms @ Imm { ( string_clone name ) F bits - open 1 } ) } {}
            ( vec_update [Row] . isa rows k \ inout Row x → v { = . x imm ( string_clone name ) } )
        } {}
        = k + k 1
    }
}

// ── table checks ────────────────────────────────────────────────

// No word may decode to two operations: two rows conflict exactly when
// their match bits agree on every bit both fix.
@ check_disjoint Isa isa → v {
    : i n ( vec_len [Row] . isa rows )
    : ~ i i 0
    ~ < i n {
        : Row a ( vec_at [Row] . isa rows i )
        : ~ i j + i 1
        ~ < j n {
            : Row b ( vec_at [Row] . isa rows j )
            ? == & ^^ . a match . b match & . a mask . b mask 0 {
                : String msg ( string_new )
                ( string_push_str msg `gen: rows overlap (a word would decode to both): ` )
                ( string_append msg . a name )
                ( string_push_str msg ` and ` )
                ( string_append msg . b name )
                ( string_push_char msg 10 )
                ( nurl_eprint ( string_data msg ) )
                ( nurl_exit 1 )
            } {}
            = j + j 1
        }
        = i + i 1
    }
}

// Row names must map to distinct OP_ constants.
@ check_opnames Isa isa → v {
    : i n ( vec_len [Row] . isa rows )
    : ~ i i 0
    ~ < i n {
        : String a ( ident . ( vec_at [Row] . isa rows i ) name )
        : ~ i j + i 1
        ~ < j n {
            ? ( string_eq a ( ident . ( vec_at [Row] . isa rows j ) name ) ) {
                ( die `two rows map to the same OP_ name: ` ( string_data a ) )
            } {}
            = j + j 1
        }
        = i + i 1
    }
}

// ── text output ─────────────────────────────────────────────────

// § stands for a backtick, which a string literal cannot hold
@ put String o s a → v {
    ? < ( nurl_str_find a `§` ) 0 { ( string_push_str o a ) ^ v } {}
    ( string_append o ( string_replace ( string_from a ) `§` ( string_data ( backtick ) ) ) )
}

@ backtick → String { : String t ( string_new ) ( string_push_char t 96 ) ^ t }

@ put2 String o s a s c → v { ( put o a ) ( put o c ) }

@ puti String o i n → v { ( string_push_int o n ) }

// an integer as a 0x… literal, no leading zeros
@ puth String o i v → v {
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
}

@ header String o s what → v {
    ( put o `// Generated by tools/gen.nu from isa/a64.isa — do not edit.\n//\n// ` )
    ( put2 o what `\n\n` )
}

// a name as part of an identifier: `add.lsl12` → `ADD_LSL12`
@ ident String name → String { ^ ( string_to_upper ( string_replace name `.` `_` ) ) }

@ low_mask i n → i { ^ - << 1 & n 63 1 }

// ── immediates ──────────────────────────────────────────────────

// The pattern that shows where an immediate format's bits sit. Every row
// naming the format puts them at the same place; a row that does not is an
// error in the table. Empty when no row names the format.
@ imm_pattern Isa isa String name → String {
    : ~ String found ( string_new )
    : i n ( vec_len [Row] . isa rows )
    : ~ i k 0
    ~ < k n {
        : Row r ( vec_at [Row] . isa rows k )
        ? ( string_eq . r imm name ) {
            ? == ( string_len found ) 0 { = found ( string_clone . r pat ) } {
                : ~ i j 0
                ? != ( string_len found ) ( string_len . r pat ) { ( die `an immediate format in two lengths: ` ( string_data name ) ) } {}
                ~ < j ( string_len found ) {
                    ? != == ( string_get found j ) 105 == ( string_get . r pat j ) 105 {
                        ( die `an immediate format at two places: ` ( string_data name ) )
                    } {}
                    = j + j 1
                }
            }
        } {}
        = k + k 1
    }
    ^ found
}

// The bits of an immediate as runs of (instruction bit, immediate bit, length)
@ imm_runs Imm m String pat → ( Vec i ) {
    : ( Vec i ) runs ( vec_new [i] )
    : i n ( string_len pat )
    : ~ i at 0
    : ~ i k 0
    ~ < k n {
        ? == ( string_get pat k ) 105 {
            ? >= at ( vec_len [i] . m bits ) { ( die `more i bits than the format has: ` ( string_data . m name ) ) } {}
            : i ib - - n 1 k
            : i vb ( vec_at [i] . m bits at )
            : i r ( vec_len [i] runs )
            ? & > r 0 & == ( vec_at [i] runs - r 3 ) + ib 1 == ( vec_at [i] runs - r 2 ) + vb 1 {
                ( vec_put [i] runs - r 3 ib ) ( vec_put [i] runs - r 2 vb ) ( vec_put [i] runs - r 1 + ( vec_at [i] runs - r 1 ) 1 )
            } { ( vec_push [i] runs ib ) ( vec_push [i] runs vb ) ( vec_push [i] runs 1 ) }
            = at + at 1
        } {}
        = k + k 1
    }
    ? != at ( vec_len [i] . m bits ) { ( die `fewer i bits than the format has: ` ( string_data . m name ) ) } {}
    ^ runs
}

// one run moved from bit `from` of `src` to bit `to`
@ put_run String o s src i from i to i len → v {
    ? > to 0 { ( put o `<< ` ) } {}
    ( put o `& ` )
    ? > from 0 { ( put2 o `>> ` src ) ( put o ` ` ) ( puti o from ) } { ( put o src ) }
    ( put o ` ` ) ( puti o ( low_mask len ) )
    ? > to 0 { ( put o ` ` ) ( puti o to ) } {}
}

@ put_runs String o ( Vec i ) runs s src b enc → v {
    : i n / ( vec_len [i] runs ) 3
    : ~ i k 1
    ~ < k n { ( put o `| ` ) = k + k 1 }
    = k 0
    ~ < k n {
        ? > k 0 { ( put o ` ` ) } {}
        : i ib ( vec_at [i] runs * k 3 )
        : i vb ( vec_at [i] runs + * k 3 1 )
        : i len ( vec_at [i] runs + * k 3 2 )
        ? enc { ( put_run o src vb ib len ) } { ( put_run o src ib vb len ) }
        = k + k 1
    }
}

@ gen_imms Isa isa → String {
    : String o ( string_new )
    ( header o `The immediates: reading one out of an instruction word, putting one into it,\n// and the fixed register-field accessors.` )
    ( put o `// A64's register fields sit at the same bits in every row that has them.\n@ a64_rd i word → i { ^ & word 31 }\n\n@ a64_rn i word → i { ^ & >> word 5 31 }\n\n@ a64_rm i word → i { ^ & >> word 16 31 }\n\n@ a64_ra i word → i { ^ & >> word 10 31 }\n\n` )
    : ~ i k 0
    ~ < k ( vec_len [Imm] . isa imms ) {
        : Imm m ( vec_at [Imm] . isa imms k )
        : String pat ( imm_pattern isa . m name )
        ? == ( string_len pat ) 0 { = k + k 1 continue } {}
        : ( Vec i ) runs ( imm_runs m pat )
        ( put2 o `@ a64_imm_extract_` ( string_data ( ident . m name ) ) )
        ( put o ` i word → i { ^ ` )
        ? . m signed { ( put o `>> << ` ) } {}
        ( put_runs o runs `word` F )
        ? . m signed { ( put o ` ` ) ( puti o - 63 . m hi ) ( put o ` ` ) ( puti o - 63 . m hi ) } {}
        ( put o ` }\n\n` )
        ( put2 o `@ a64_imm_insert_` ( string_data ( ident . m name ) ) )
        ( put o ` i imm → i { ^ ` )
        ( put_runs o runs `imm` T )
        ( put o ` }\n\n` )
        = k + k 1
    }
    // the dispatchers, by the format numbers ops.nu declares (0 is none;
    // a format no row uses has no arm and reads as 0)
    ( put o `// the immediate of a word, by its format's number (IMMF_*)\n@ a64_imm_extract i fmt i word → i {\n    ?? fmt {\n` )
    = k 0
    ~ < k ( vec_len [Imm] . isa imms ) {
        : Imm m ( vec_at [Imm] . isa imms k )
        ? == ( string_len ( imm_pattern isa . m name ) ) 32 {
            ( put o `        ` ) ( puti o + k 1 ) ( put2 o ` → { ^ ( a64_imm_extract_` ( string_data ( ident . m name ) ) ) ( put o ` word ) }\n` )
        } {}
        = k + k 1
    }
    ( put o `        _ → { ^ 0 }\n    }\n}\n\n// the bits an immediate puts into a word, by its format's number\n@ a64_imm_insert i fmt i imm → i {\n    ?? fmt {\n` )
    = k 0
    ~ < k ( vec_len [Imm] . isa imms ) {
        : Imm m ( vec_at [Imm] . isa imms k )
        ? == ( string_len ( imm_pattern isa . m name ) ) 32 {
            ( put o `        ` ) ( puti o + k 1 ) ( put2 o ` → { ^ ( a64_imm_insert_` ( string_data ( ident . m name ) ) ) ( put o ` imm ) }\n` )
        } {}
        = k + k 1
    }
    ( put o `        _ → { ^ 0 }\n    }\n}\n` )
    ^ o
}

// ── operation numbers and facts ─────────────────────────────────

@ begin_fact String o s name s ty → v {
    ( put2 o `@ ` name ) ( put2 o ` i op → ` ty ) ( put o ` {\n    ?? op {\n` )
}

@ fact_i String o i op i val → v {
    ( put o `        ` ) ( puti o op ) ( put o ` → { ^ ` ) ( puti o val ) ( put o ` }\n` )
}

@ fact_h String o i op i val → v {
    ( put o `        ` ) ( puti o op ) ( put o ` → { ^ ` ) ( puth o val ) ( put o ` }\n` )
}

@ fact_s String o i op String val → v {
    ( put o `        ` ) ( puti o op ) ( put2 o ` → { ^ §` ( string_data val ) ) ( put o `§ }\n` )
}

@ end_fact String o s none → v { ( put2 o `        _ → { ^ ` none ) ( put o ` }\n    }\n}\n\n` ) }

// which fields a row's pattern carries: bit 0 d, 1 n, 2 m, 3 a, 4 c, 5 imm
@ fields_of Row r → i {
    : ~ i a 0
    ? >= . r dlo 0 { = a | a 1 } {}
    ? >= . r nlo 0 { = a | a 2 } {}
    ? >= . r mlo 0 { = a | a 4 } {}
    ? >= . r alo 0 { = a | a 8 } {}
    ? >= . r clo 0 { = a | a 16 } {}
    ? > ( string_len . r imm ) 0 { = a | a 32 } {}
    ^ a
}

@ gen_ops Isa isa → String {
    : String o ( string_new )
    ( header o `The operations: their numbers, and per operation its fixed-bit mask and\n// match, name, class, immediate format, condition-field place, fields and\n// operand string.` )
    : i n ( vec_len [Row] . isa rows )
    ( put o `// operation numbers, 0..n-1\n` )
    : ~ i k 0
    ~ < k n {
        ( put2 o `: i OP_` ( string_data ( ident . ( vec_at [Row] . isa rows k ) name ) ) )
        ( put o ` ` ) ( puti o k ) ( put o `\n` )
        = k + k 1
    }
    : String cnt ( string_new )
    ( puti cnt n )
    ( put2 o `: i OP_COUNT ` ( string_data cnt ) )
    ( put o `\n\n// immediate-format numbers; IMMF_NONE is 0\n: i IMMF_NONE 0\n` )
    = k 0
    ~ < k ( vec_len [Imm] . isa imms ) {
        ( put2 o `: i IMMF_` ( string_data ( ident . ( vec_at [Imm] . isa imms k ) name ) ) )
        ( put o ` ` ) ( puti o + k 1 ) ( put o `\n` )
        = k + k 1
    }
    ( put o `\n` )
    ( begin_fact o `a64_op_mask` `i` )
    = k 0
    ~ < k n { ( fact_h o k . ( vec_at [Row] . isa rows k ) mask ) = k + k 1 }
    ( end_fact o `0` )
    ( begin_fact o `a64_op_match` `i` )
    = k 0
    ~ < k n { ( fact_h o k . ( vec_at [Row] . isa rows k ) match ) = k + k 1 }
    ( end_fact o `0` )
    ( begin_fact o `a64_op_name` `s` )
    = k 0
    ~ < k n { ( fact_s o k . ( vec_at [Row] . isa rows k ) name ) = k + k 1 }
    ( end_fact o `§§` )
    ( begin_fact o `a64_op_class` `s` )
    = k 0
    ~ < k n { ( fact_s o k . ( vec_at [Row] . isa rows k ) cls ) = k + k 1 }
    ( end_fact o `§§` )
    ( begin_fact o `a64_op_immname` `s` )
    = k 0
    ~ < k n { ( fact_s o k . ( vec_at [Row] . isa rows k ) imm ) = k + k 1 }
    ( end_fact o `§§` )
    ( begin_fact o `a64_op_operands` `s` )
    = k 0
    ~ < k n { ( fact_s o k . ( vec_at [Row] . isa rows k ) ops ) = k + k 1 }
    ( end_fact o `§§` )
    ( begin_fact o `a64_op_immfmt` `i` )
    = k 0
    ~ < k n {
        : Row r ( vec_at [Row] . isa rows k )
        ? > ( string_len . r imm ) 0 { ( fact_i o k + 1 ( find_imm isa . r imm ) ) } { ( fact_i o k 0 ) }
        = k + k 1
    }
    ( end_fact o `0` )
    // the condition field's low bit; only the rows that have one need an arm
    ( begin_fact o `a64_op_cshift` `i` )
    = k 0
    ~ < k n {
        : Row r ( vec_at [Row] . isa rows k )
        ? >= . r clo 0 { ( fact_i o k . r clo ) } {}
        = k + k 1
    }
    ( end_fact o `-1` )
    ( begin_fact o `a64_op_fields` `i` )
    = k 0
    ~ < k n { ( fact_i o k ( fields_of ( vec_at [Row] . isa rows k ) ) ) = k + k 1 }
    ( end_fact o `0` )
    ^ o
}

// ── the decoder ─────────────────────────────────────────────────

// A flat mask/match chain in table order. check_disjoint has verified that
// no word satisfies two rows, so the order cannot change the answer.
// (Top-byte bucketing is not used: b/bl/adr/adrp leave bits of the top byte
// free, so such a row would belong to several buckets.)
// The rows are sorted by the word's top byte into the arms of one match; a row
// that leaves bits of it open stands in every arm it can be met in.
@ gen_decode Isa isa → String {
    : String o ( string_new )
    ( header o `The decoder: instruction word to operation number, -1 for unknown.\n// The top byte chooses the rows that are compared. No two rows meet.` )
    ( put o `$ §ops.nu§\n\n@ a64_decode i word → i {\n    ?? & >> word 24 255 {\n` )
    : i n ( vec_len [Row] . isa rows )
    : ~ i top 0
    ~ < top 256 {
        : ~ b open F
        : ~ i k 0
        ~ < k n {
            : Row r ( vec_at [Row] . isa rows k )
            : i tm & >> . r mask 24 255
            ? == & top tm & >> . r match 24 255 {
                ? ! open { ( put o `        ` ) ( puti o top ) ( put o ` → {\n` ) = open T } {}
                ( put o `            ? == & word ` ) ( puth o . r mask ) ( put o ` ` ) ( puth o . r match )
                ( put2 o ` { ^ OP_` ( string_data ( ident . r name ) ) )
                ( put o ` } {}\n` )
            } {}
            = k + k 1
        }
        ? open { ( put o `        }\n` ) } {}
        = top + top 1
    }
    ( put o `        _ → {}\n    }\n    ^ -1\n}\n` )
    ^ o
}

// ── the encoder ─────────────────────────────────────────────────

// one register or condition field moved into the word: `& rd 31` at bit 0,
// `<< & rn 31 5` above it; emits nothing when the pattern lacks the field
@ put_field String o s arg String pat i ch → v {
    : i at ( low_ch pat ch )
    ? < at 0 { ^ v } {}
    : i len ( count_ch pat ch )
    ? > at 0 { ( put o `<< ` ) } {}
    ( put2 o `& ` arg ) ( put o ` ` ) ( puti o ( low_mask len ) )
    ? > at 0 { ( put o ` ` ) ( puti o at ) } {}
}

@ gen_encode Isa isa → String {
    : String o ( string_new )
    ( header o `The encoder: operation number + registers + condition + immediate to a word.\n// The exact inverse of a64_decode and the field extracts: the row's match\n// bits, then each field its pattern carries, then the immediate.` )
    ( put o `$ §ops.nu§\n$ §imm.nu§\n\n@ a64_encode i op i rd i rn i rm i ra i c i imm → i {\n    ?? op {\n` )
    : i n ( vec_len [Row] . isa rows )
    : ~ i k 0
    ~ < k n {
        : Row r ( vec_at [Row] . isa rows k )
        // the terms, or-ed together: match, the fields, the immediate
        : ( Vec String ) terms ( vec_new [String] )
        : String t ( string_new )
        ( puth t . r match )
        ( vec_push [String] terms t )
        : ~ String f ( string_new )
        ( put_field f `rd` . r pat 100 )
        ? > ( string_len f ) 0 { ( vec_push [String] terms ( string_clone f ) ) = f ( string_new ) } {}
        ( put_field f `rn` . r pat 110 )
        ? > ( string_len f ) 0 { ( vec_push [String] terms ( string_clone f ) ) = f ( string_new ) } {}
        ( put_field f `rm` . r pat 109 )
        ? > ( string_len f ) 0 { ( vec_push [String] terms ( string_clone f ) ) = f ( string_new ) } {}
        ( put_field f `ra` . r pat 97 )
        ? > ( string_len f ) 0 { ( vec_push [String] terms ( string_clone f ) ) = f ( string_new ) } {}
        ( put_field f `c` . r pat 99 )
        ? > ( string_len f ) 0 { ( vec_push [String] terms ( string_clone f ) ) = f ( string_new ) } {}
        ? > ( string_len . r imm ) 0 {
            : String g ( string_new )
            ( put2 g `( a64_imm_insert_` ( string_data ( ident . r imm ) ) )
            ( put g ` imm )` )
            ( vec_push [String] terms g )
        } {}
        // emit: one fewer `|` than terms, then the terms
        : i m ( vec_len [String] terms )
        ( put o `        ` ) ( puti o k ) ( put o ` → { ^ ` )
        : ~ i j 1
        ~ < j m { ( put o `| ` ) = j + j 1 }
        = j 0
        ~ < j m {
            ? > j 0 { ( put o ` ` ) } {}
            ( put o ( string_data ( vec_at [String] terms j ) ) )
            = j + j 1
        }
        ( put2 o ` }  // ` ( string_data . r name ) )
        ( put o `\n` )
        = k + k 1
    }
    ( put o `        _ → { ^ -1 }\n    }\n}\n` )
    ^ o
}

// ── the disassembler's tables ───────────────────────────────────

@ gen_disasm_tables Isa isa → String {
    : String o ( string_new )
    ( header o `Per-operation name and operands strings for the disassembler.\n// The tables themselves live in ops.nu (a64_op_name / a64_op_operands).` )
    ( put o `$ §ops.nu§\n\n@ a64_disasm_name i op → s { ^ ( a64_op_name op ) }\n\n@ a64_disasm_operands i op → s { ^ ( a64_op_operands op ) }\n` )
    ^ o
}

// ── main ────────────────────────────────────────────────────────

@ path String root s rel → String {
    : String p ( string_clone root )
    ( put2 p `/` rel )
    ^ p
}

@ emit String root s rel String text b check → b {
    : String p ( path root rel )
    : String t ( string_trim_end text )
    ( put t `\n` )
    ? check {
        ? ( string_eq ( read_text p ) t ) { ^ T } {}
        ( nurl_eprint ( nurl_str_cat3 `gen: ` ( string_data p ) ` is not what isa/a64.isa says; run tools/gen.nu\n` ) )
        ^ F
    } {}
    ?? ( write_file ( string_data p ) ( string_data t ) ) { T _ → { ^ T } F e → { ( die `cannot write ` ( string_data p ) ) ^ F } }
}

@ main → i {
    : ( Vec String ) argv ( env_args_list )
    ? < ( vec_len [String] argv ) 2 { ( nurl_eprint `usage: gen <package root> [--check]\n` ) ^ 2 } {}
    : String root ( string_clone ( vec_at [String] argv 1 ) )
    : b check & > ( vec_len [String] argv ) 2 ( string_eq ( vec_at [String] argv 2 ) ( string_from `--check` ) )
    : ~ Isa isa @ Isa { ( vec_new [Imm] ) ( vec_new [Row] ) }
    ( load_table isa ( read_text ( path root `isa/a64.isa` ) ) )
    ? == ( vec_len [Row] . isa rows ) 0 { ( die `no rows in the table` `` ) } {}
    ( own_formats isa )
    ( check_disjoint isa )
    ( check_opnames isa )
    : ~ b ok T
    ? ! ( emit root `src/gen/ops.nu` ( gen_ops isa ) check ) { = ok F } {}
    ? ! ( emit root `src/gen/imm.nu` ( gen_imms isa ) check ) { = ok F } {}
    ? ! ( emit root `src/gen/decode.nu` ( gen_decode isa ) check ) { = ok F } {}
    ? ! ( emit root `src/gen/encode.nu` ( gen_encode isa ) check ) { = ok F } {}
    ? ! ( emit root `src/gen/disasm_tables.nu` ( gen_disasm_tables isa ) check ) { = ok F } {}
    ^ ? ok 0 1
}
