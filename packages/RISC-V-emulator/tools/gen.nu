// tools/gen.nu — writes src/gen/ from the instruction table.
//
//   gen <package root>            write the files
//   gen <package root> --check    exit 1 when a file is not what the table says
//
// isa/*.isa holds the instructions (the format is described at its top) and
// isa/interp.tmpl the interpreter's loop with one arm per instruction class.
// Nothing under src/gen/ is written by hand.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/ext/env.nu`

// An immediate format: which bit of the immediate each `i` of a pattern is.
: Imm { String name b signed ( Vec i ) bits i hi }

: Row {
    String name
    String pat  // the pattern without its underscores
    String imm  // immediate format, empty for none
    String ops  // disassembly operands
    ( Vec String ) cls  // class and parameters
    String sem  // semantics, or the base instruction of a compressed row
    String cond  // a compressed row's condition
    i mask
    i match
    i short  // 1 when a compressed row expands to this instruction
}

: Arm { String cls String text }

: Isa { ( Vec Imm ) imms ( Vec Row ) rows ( Vec Row ) crows ( Vec Arm ) arms }

@ die s a s c → v { ( nurl_eprint ( nurl_str_cat4 `gen: ` a c `\n` ) ) ( nurl_exit 1 ) }

@ words String t → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : ( Vec String ) parts ( string_split t ` ` )
    ~ w parts { ? > ( string_len w ) 0 { ( vec_push [String] out ( string_clone w ) ) } {} }
    ^ out
}

@ word ( Vec String ) w i k → s { ^ ? < k ( vec_len [String] w ) ( string_data ( vec_at [String] w k ) ) `` }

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
    : ( Vec i ) bits ( parse_bits ( vec_at [String] w 3 ) )
    : ~ i hi 0
    ~ x bits { ? > x hi { = hi x } {} }
    ^ @ Imm { ( string_clone ( vec_at [String] w 1 ) ) ( string_eq ( vec_at [String] w 2 ) ( string_from `s` ) ) bits hi }
}

@ field ( Vec String ) c i k → String {
    ? >= k ( vec_len [String] c ) { ^ ( string_new ) } {}
    ^ ( string_replace ( string_trim ( vec_at [String] c k ) ) `\\|` `|` )
}

@ parse_row String line → Row {
    // a row's last column may be empty: keep its separator
    : ( Vec String ) c ( string_split ( string_concat line ( string_from ` ` ) ) ` | ` )
    ? < ( vec_len [String] c ) 4 { ( die `a row needs more columns: ` ( string_data line ) ) } {}
    : String pat ( string_replace ( field c 1 ) `_` `` )
    : i n ( string_len pat )
    ? & != n 32 != n 16 { ( die `a pattern has 32 or 16 bits: ` ( string_data line ) ) } {}
    : ~ i mask 0
    : ~ i match 0
    : ~ i k 0
    ~ < k n {
        : i ch ( string_get pat k )
        : i bit << 1 - - n 1 k
        ? | == ch 48 == ch 49 { = mask | mask bit } {}
        ? == ch 49 { = match | match bit } {}
        = k + k 1
    }
    // a compressed row: what it stands for, then its condition
    ? == n 16 { ^ @ Row { ( field c 0 ) pat ( field c 2 ) ( string_new ) ( vec_new [String] ) ( field c 3 ) ( field c 4 ) mask match 0 } } {}
    ^ @ Row { ( field c 0 ) pat ( field c 2 ) ( field c 3 ) ( words ( field c 4 ) ) ( field c 5 ) ( string_new ) mask match 0 }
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
        ? ( string_starts_with t `[` ) { continue } {}
        ? ( string_starts_with t `imm ` ) { ( vec_push [Imm] . isa imms ( parse_imm t ) ) continue } {}
        : Row r ( parse_row line )
        ? == ( string_len . r pat ) 16 { ( vec_push [Row] . isa crows r ) } { ( vec_push [Row] . isa rows r ) }
    }
}

@ find_row Isa isa s name → i {
    : ~ i k 0
    ~ < k ( vec_len [Row] . isa rows ) {
        ? != 0 ( nurl_str_eq ( string_data . ( vec_at [Row] . isa rows k ) name ) name ) { ^ k } {}
        = k + k 1
    }
    ( die `no instruction named ` name )
    ^ 0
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

// ── text output ─────────────────────────────────────────────────

// § stands for a backtick, which a string literal cannot hold
@ put String o s a → v {
    ? < ( nurl_str_find a `§` ) 0 { ( string_push_str o a ) ^ v } {}
    ( string_append o ( string_replace ( string_from a ) `§` ( string_data ( backtick ) ) ) )
}

@ backtick → String { : String t ( string_new ) ( string_push_char t 96 ) ^ t }

@ put2 String o s a s c → v { ( put o a ) ( put o c ) }

@ puti String o i n → v { ( string_push_int o n ) }

@ header String o s what → v {
    ( put o `// Generated by tools/gen.nu from isa/ — do not edit.\n//\n// ` )
    ( put2 o what `\n\n` )
}

// a name as part of an identifier: `fence.i` → `FENCE_I`
@ ident String name → String { ^ ( string_to_upper ( string_replace name `.` `_` ) ) }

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

// ── immediates ──────────────────────────────────────────────────

// The pattern that shows where an immediate format's bits sit. Every row
// naming the format puts them at the same place; a row that does not is an
// error in the table.
@ imm_pattern Isa isa String name → String {
    : ~ String found ( string_new )
    : ~ i pass 0
    ~ < pass 2 {
        : i n ? == pass 0 ( vec_len [Row] . isa rows ) ( vec_len [Row] . isa crows )
        : ~ i k 0
        ~ < k n {
            : Row r ? == pass 0 ( vec_at [Row] . isa rows k ) ( vec_at [Row] . isa crows k )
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
        = pass + pass 1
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

@ low_mask i n → i { ^ - << 1 & n 63 1 }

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
    ( header o `The immediates: reading one out of an instruction, putting one into it.` )
    : ~ i k 0
    ~ < k ( vec_len [Imm] . isa imms ) {
        : Imm m ( vec_at [Imm] . isa imms k )
        : String pat ( imm_pattern isa . m name )
        ? == ( string_len pat ) 0 { = k + k 1 continue } {}
        : ( Vec i ) runs ( imm_runs m pat )
        ( put2 o `@ imm_get_` ( string_data . m name ) ) ( put o ` i w → i { ^ ` )
        ? . m signed { ( put o `>> << ` ) } {}
        ( put_runs o runs `w` F )
        ? . m signed { ( put o ` ` ) ( puti o - 63 . m hi ) ( put o ` ` ) ( puti o - 63 . m hi ) } {}
        ( put o ` }\n\n` )
        ( put2 o `@ imm_put_` ( string_data . m name ) ) ( put o ` i val → i { ^ ` )
        ( put_runs o runs `val` T )
        ( put o ` }\n\n` )
        = k + k 1
    }
    ( put o `// the immediate of a 32-bit instruction, by its format's number\n@ isa_imm i fmt i w → i {\n    ?? fmt {\n` )
    = k 0
    ~ < k ( vec_len [Imm] . isa imms ) {
        : Imm m ( vec_at [Imm] . isa imms k )
        ? == ( string_len ( imm_pattern isa . m name ) ) 32 {
            ( put o `        ` ) ( puti o + k 1 ) ( put2 o ` → { ^ ( imm_get_` ( string_data . m name ) ) ( put o ` w ) }\n` )
        } {}
        = k + k 1
    }
    ( put o `        _ → { ^ 0 }\n    }\n}\n\n@ isa_imm_put i fmt i val → i {\n    ?? fmt {\n` )
    = k 0
    ~ < k ( vec_len [Imm] . isa imms ) {
        : Imm m ( vec_at [Imm] . isa imms k )
        ? == ( string_len ( imm_pattern isa . m name ) ) 32 {
            ( put o `        ` ) ( puti o + k 1 ) ( put2 o ` → { ^ ( imm_put_` ( string_data . m name ) ) ( put o ` val ) }\n` )
        } {}
        = k + k 1
    }
    ( put o `        _ → { ^ 0 }\n    }\n}\n` )
    ^ o
}

// ── operation numbers and facts ─────────────────────────────────

@ is_digits String t → b {
    : ~ i k 0
    ~ < k ( string_len t ) {
        : i ch ( string_get t k )
        ? | < ch 48 > ch 57 { ^ F } {}
        = k + k 1
    }
    ^ > ( string_len t ) 0
}

@ index_of ( Vec String ) v String t → i {
    : ~ i k 0
    ~ < k ( vec_len [String] v ) { ? ( string_eq ( vec_at [String] v k ) t ) { ^ k } {} = k + k 1 }
    ^ -1
}

// the class names, and the parameter names that are not numbers, in the
// order the table first uses them
@ class_names Isa isa → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    ~ r . isa rows {
        : String c ( string_clone ( vec_at [String] . r cls 0 ) )
        ? < ( index_of out c ) 0 { ( vec_push [String] out c ) } {}
    }
    ^ out
}

@ param_names Isa isa → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    ~ r . isa rows {
        : ~ i k 1
        ~ < k ( vec_len [String] . r cls ) {
            : String c ( string_clone ( vec_at [String] . r cls k ) )
            ? & ! ( is_digits c ) < ( index_of out c ) 0 { ( vec_push [String] out c ) } {}
            = k + k 1
        }
    }
    ^ out
}

// a class parameter as a number: itself, or 100 + its place among the names
@ param_val ( Vec String ) names Row r i k → i {
    ? >= k ( vec_len [String] . r cls ) { ^ 0 } {}
    : String c ( string_clone ( vec_at [String] . r cls k ) )
    ? ( is_digits c ) { ^ ( num c ) } {}
    ^ + 100 ( index_of names c )
}

// which registers an instruction names, from the operand column
@ attr_of Row r → i {
    : ( Vec String ) ops ( string_split . r ops `,` )
    : ~ i a 0
    ~ t ops {
        : s w ( string_data t )
        ? != 0 ( nurl_str_eq w `rd` ) { = a | a 1 } {}
        ? != 0 ( nurl_str_eq w `fd` ) { = a | a 2 } {}
        ? | | != 0 ( nurl_str_eq w `rs1` ) != 0 ( nurl_str_eq w `mem` ) != 0 ( nurl_str_eq w `addr` ) { = a | a 4 } {}
        ? != 0 ( nurl_str_eq w `fs1` ) { = a | a 8 } {}
        ? != 0 ( nurl_str_eq w `rs2` ) { = a | a 16 } {}
        ? != 0 ( nurl_str_eq w `fs2` ) { = a | a 32 } {}
        ? != 0 ( nurl_str_eq w `fs3` ) { = a | a 64 } {}
    }
    ? >= ( low_ch . r pat 109 ) 0 { = a | a 128 } {}
    // the F and D extensions' classes, a compare or a move included
    : String c ( string_clone ( vec_at [String] . r cls 0 ) )
    ? & ( string_starts_with c `f` ) ! ( string_starts_with c `fence` ) { = a | a 256 } {}
    ^ a
}

@ begin_fact String o s name s ty → v {
    ( put2 o `@ ` name ) ( put2 o ` i op → ` ty ) ( put o ` {\n    ?? op {\n` )
}

@ fact String o i op i val → v {
    ( put o `        ` ) ( puti o op ) ( put o ` → { ^ ` ) ( puti o val ) ( put o ` }\n` )
}

@ fact_s String o i op String val → v {
    ( put o `        ` ) ( puti o op ) ( put2 o ` → { ^ §` ( string_data val ) ) ( put o `§ }\n` )
}

@ end_fact String o s none → v { ( put2 o `        _ → { ^ ` none ) ( put o ` }\n    }\n}\n\n` ) }

@ gen_ops Isa isa → String {
    : String o ( string_new )
    ( header o `The operations: their numbers, classes and facts.` )
    : ( Vec String ) cls ( class_names isa )
    : ( Vec String ) par ( param_names isa )
    : i n ( vec_len [Row] . isa rows )
    ( put o `// how many operations there are; 0 is not one of them\n: i OP_COUNT ` ) ( puti o n ) ( put o `\n\n` )
    : ~ i k 0
    ~ < k n {
        ( put2 o `: i OP_` ( string_data ( ident . ( vec_at [Row] . isa rows k ) name ) ) ) ( put o ` ` ) ( puti o + k 1 ) ( put o `\n` )
        = k + k 1
    }
    ( put o `\n// the classes\n` )
    = k 0
    ~ < k ( vec_len [String] cls ) {
        ( put2 o `: i CL_` ( string_data ( ident ( vec_at [String] cls k ) ) ) ) ( put o ` ` ) ( puti o + k 1 ) ( put o `\n` )
        = k + k 1
    }
    ( put o `\n// the class parameters that are names\n` )
    = k 0
    ~ < k ( vec_len [String] par ) {
        ( put2 o `: i P_` ( string_data ( ident ( vec_at [String] par k ) ) ) ) ( put o ` ` ) ( puti o + k 100 ) ( put o `\n` )
        = k + k 1
    }
    ( put o `\n// the immediate formats\n` )
    = k 0
    ~ < k ( vec_len [Imm] . isa imms ) {
        ( put2 o `: i IMM_` ( string_data . ( vec_at [Imm] . isa imms k ) name ) ) ( put o ` ` ) ( puti o + k 1 ) ( put o `\n` )
        = k + k 1
    }
    ( put o `\n// the registers an operation names, and whether it has a rounding mode\n: i AT_RD 1\n: i AT_FD 2\n: i AT_RS1 4\n: i AT_FS1 8\n: i AT_RS2 16\n: i AT_FS2 32\n: i AT_FS3 64\n: i AT_RM 128\n// it needs the floating-point unit\n: i AT_FLOAT 256\n\n` )
    ( begin_fact o `isa_class` `i` )
    = k 0
    ~ < k n { ( fact o + k 1 + 1 ( index_of cls ( string_clone ( vec_at [String] . ( vec_at [Row] . isa rows k ) cls 0 ) ) ) ) = k + k 1 }
    ( end_fact o `0` )
    : ~ i p 1
    ~ < p 4 {
        ( put o `@ isa_p` ) ( puti o p ) ( put o ` i op → i {\n    ?? op {\n` )
        = k 0
        ~ < k n {
            : i val ( param_val par ( vec_at [Row] . isa rows k ) p )
            ? != val 0 { ( fact o + k 1 val ) } {}
            = k + k 1
        }
        ( end_fact o `0` )
        = p + p 1
    }
    ( begin_fact o `isa_attr` `i` )
    = k 0
    ~ < k n { ( fact o + k 1 ( attr_of ( vec_at [Row] . isa rows k ) ) ) = k + k 1 }
    ( end_fact o `0` )
    ( begin_fact o `isa_immfmt` `i` )
    = k 0
    ~ < k n {
        : Row r ( vec_at [Row] . isa rows k )
        ? > ( string_len . r imm ) 0 { ( fact o + k 1 + 1 ( find_imm isa . r imm ) ) } {}
        = k + k 1
    }
    ( end_fact o `0` )
    ( begin_fact o `isa_mask` `i` )
    = k 0
    ~ < k n { ( fact o + k 1 . ( vec_at [Row] . isa rows k ) mask ) = k + k 1 }
    ( end_fact o `0` )
    ( begin_fact o `isa_match` `i` )
    = k 0
    ~ < k n { ( fact o + k 1 . ( vec_at [Row] . isa rows k ) match ) = k + k 1 }
    ( end_fact o `0` )
    ( begin_fact o `isa_name` `s` )
    = k 0
    ~ < k n { ( fact_s o + k 1 . ( vec_at [Row] . isa rows k ) name ) = k + k 1 }
    ( end_fact o `§unknown§` )
    ( begin_fact o `isa_operands` `s` )
    = k 0
    ~ < k n { ( fact_s o + k 1 . ( vec_at [Row] . isa rows k ) ops ) = k + k 1 }
    ( end_fact o `§§` )
    // the compressed encodings, by their row
    : i nc ( vec_len [Row] . isa crows )
    ( put o `// the compressed encodings, numbered from 1: fixed bits, their values, name\n: i COMPRESSED_COUNT ` ) ( puti o nc ) ( put o `\n\n` )
    ( begin_fact o `isa_c_mask` `i` )
    = k 0
    ~ < k nc { ( fact o + k 1 . ( vec_at [Row] . isa crows k ) mask ) = k + k 1 }
    ( end_fact o `0` )
    ( begin_fact o `isa_c_match` `i` )
    = k 0
    ~ < k nc { ( fact o + k 1 . ( vec_at [Row] . isa crows k ) match ) = k + k 1 }
    ( end_fact o `0` )
    ( begin_fact o `isa_c_name` `s` )
    = k 0
    ~ < k nc { ( fact_s o + k 1 . ( vec_at [Row] . isa crows k ) name ) = k + k 1 }
    ( end_fact o `§unknown§` )
    ^ o
}

// ── the decoder ─────────────────────────────────────────────────

@ indent String o i n → v { : ~ i k 0 ~ < k n { ( put o `    ` ) = k + k 1 } }

@ bits_of i mask → i { : ~ i n 0 : ~ i m mask ~ != m 0 { = m & m - m 1 = n + n 1 } ^ n }

// Is the field [at, at+len) fixed in every one of these rows?
@ all_fixed Isa isa ( Vec i ) rs i at i len → b {
    : i m << ( low_mask len ) at
    ~ r rs { ? != & . ( vec_at [Row] . isa rows r ) mask m m { ^ F } {} }
    ^ T
}

@ field_val Isa isa i r i at i len → i { ^ & >> . ( vec_at [Row] . isa rows r ) match at ( low_mask len ) }

@ has ( Vec i ) v i t → b { ~ x v { ? == x t { ^ T } {} } ^ F }

@ distinct Isa isa ( Vec i ) rs i at i len → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    ~ r rs { : i val ( field_val isa r at len ) ? ! ( has out val ) { ( vec_push [i] out val ) } {} }
    ^ out
}

// The decision tree of a group of rows: split on a field that is fixed in
// all of them while there are more than two, then compare the whole
// encoding. Each comparison takes every fixed bit, so what a split leaves
// out cannot be missed.
@ gen_group String o Isa isa ( Vec i ) rs i depth i used → v {
    ? > ( vec_len [i] rs ) 2 {
        : ~ i best 0
        : ~ i bat 0
        : ~ i blen 0
        : ~ i bid 0
        : ~ i c 0
        ~ < c 4 {
            // funct3, funct7, funct5, rs2
            : i at ?? c { 0 → 12 1 → 25 2 → 27 _ → 20 }
            : i len ?? c { 0 → 3 1 → 7 2 → 5 _ → 5 }
            ? & == 0 & used << 1 c ( all_fixed isa rs at len ) {
                : i d ( vec_len [i] ( distinct isa rs at len ) )
                ? > d best { = best d = bat at = blen len = bid c } {}
            } {}
            = c + c 1
        }
        ? > best 1 {
            ( indent o depth ) ( put o `?? & >> w ` ) ( puti o bat ) ( put o ` ` ) ( puti o ( low_mask blen ) ) ( put o ` {\n` )
            : ( Vec i ) vals ( distinct isa rs bat blen )
            ~ val vals {
                : ( Vec i ) sub ( vec_new [i] )
                ~ r rs { ? == ( field_val isa r bat blen ) val { ( vec_push [i] sub r ) } {} }
                ( indent o + depth 1 ) ( puti o val ) ( put o ` → {\n` )
                ( gen_group o isa sub + depth 2 | used << 1 bid )
                ( indent o + depth 1 ) ( put o `}\n` )
            }
            ( indent o + depth 1 ) ( put o `_ → {}\n` )
            ( indent o depth ) ( put o `}\n` )
            ^ v
        } {}
    } {}
    ~ r rs {
        : Row row ( vec_at [Row] . isa rows r )
        ( indent o depth ) ( put o `? == & w ` ) ( puti o . row mask ) ( put o ` ` ) ( puti o . row match )
        ( put o ` { ^ ` ) ( puti o + r 1 ) ( put2 o ` } {}  // ` ( string_data . row name ) ) ( put o `\n` )
    }
}

@ gen_decode32 String o Isa isa → v {
    : i n ( vec_len [Row] . isa rows )
    : ( Vec i ) opcodes ( vec_new [i] )
    : ~ i k 0
    ~ < k n {
        ? != & . ( vec_at [Row] . isa rows k ) mask 127 127 { ( die `the opcode of a 32-bit row is fixed: ` ( string_data . ( vec_at [Row] . isa rows k ) name ) ) } {}
        : i op ( field_val isa k 0 7 )
        ? != & op 3 3 { ( die `a 32-bit opcode ends in 11: ` ( string_data . ( vec_at [Row] . isa rows k ) name ) ) } {}
        ? ! ( has opcodes op ) { ( vec_push [i] opcodes op ) } {}
        = k + k 1
    }
    ~ op opcodes {
        ( put o `@ __dec_` ) ( puti o op ) ( put o ` i w → i {\n` )
        : ( Vec i ) rs ( vec_new [i] )
        = k 0
        ~ < k n { ? == ( field_val isa k 0 7 ) op { ( vec_push [i] rs k ) } {} = k + k 1 }
        ( gen_group o isa rs 1 0 )
        ( put o `    ^ 0\n}\n\n` )
    }
    ( put o `// the operation a 32-bit instruction word encodes, 0 for none\n@ isa_decode i w → i {\n    ?? & w 127 {\n` )
    ~ op opcodes { ( put o `        ` ) ( puti o op ) ( put o ` → { ^ ( __dec_` ) ( puti o op ) ( put o ` w ) }\n` ) }
    ( put o `        _ → { ^ 0 }\n    }\n}\n\n` )
}

// One register operand of a compressed row's base instruction: a field
// letter, or a fixed register `x2`
@ c_reg String o String pat String t i to → v {
    : i ch ( string_get t 0 )
    ? == ch 95 { ^ v } {}
    ? == ch 120 {
        : i r ( num ( string_substr t 1 - ( string_len t ) 1 ) )
        ? != r 0 { ( put o `| ` ) ( puti o << r to ) ( put o ` ` ) } {}
        ^ v
    } {}
    : i at ( low_ch pat ch )
    ? < at 0 { ( die `a compressed row uses a field its pattern lacks: ` ( string_data pat ) ) } {}
    : i len ( count_ch pat ch )
    ( put o `| << ` )
    ? == len 3 { ( put o `+ 8 ` ) } {}
    ( put_run o `w` at 0 len )
    ( put o ` ` ) ( puti o to ) ( put o ` ` )
}

@ gen_expand String o Isa isa → v {
    ( put o `// the 32-bit instruction a compressed one stands for, 0 for none\n@ isa_expand i w → i {\n` )
    : i n ( vec_len [Row] . isa crows )
    ? == n 0 { ( put o `    ^ 0\n}\n` ) ^ v } {}
    ( put o `    ?? | << & w 3 3 >> w 13 {\n` )
    : ~ i key 0
    ~ < key 24 {
        // the rows of this quadrant and funct3, the most specific first
        : ( Vec i ) rs ( vec_new [i] )
        : ~ i want 16
        ~ >= want 0 {
            : ~ i k 0
            ~ < k n {
                : Row r ( vec_at [Row] . isa crows k )
                ? & == | << & . r match 3 3 >> . r match 13 key == ( bits_of . r mask ) want { ( vec_push [i] rs k ) } {}
                = k + k 1
            }
            = want - want 1
        }
        ? > ( vec_len [i] rs ) 0 {
            ( put o `        ` ) ( puti o key ) ( put o ` → {\n` )
            ~ k rs {
                : Row r ( vec_at [Row] . isa crows k )
                : ( Vec String ) t ( words . r sem )
                : Row base ( vec_at [Row] . isa rows ( find_row isa ( word t 0 ) ) )
                : i nc ? == ( string_len . r cond ) 0 0 ( vec_len [String] ( string_split . r cond `,` ) )
                ( put o `            ? ` )
                // prefix notation: one `&` before each condition but the last
                ( put o ? > nc 0 `& ` `` )
                ( put o `== & w ` ) ( puti o . r mask ) ( put o ` ` ) ( puti o . r match )
                ? > nc 1 { ( put o ` &` ) } {}
                ( c_cond1 o . r pat . r cond )
                ( put o ` { ^ ` )
                : String e ( string_new )
                ( c_reg e . r pat ( vec_at [String] t 1 ) 7 )
                ( c_reg e . r pat ( vec_at [String] t 2 ) 15 )
                ( c_reg e . r pat ( vec_at [String] t 3 ) 20 )
                ? > ( string_len . r imm ) 0 {
                    ( put2 e `| ( imm_put_` ( string_data . base imm ) ) ( put2 e ` ( imm_get_` ( string_data . r imm ) ) ( put e ` w ) ) ` )
                } {}
                ( string_append o e )
                ( puti o . base match )
                ( put2 o ` } {}  // ` ( string_data . r name ) ) ( put o `\n` )
            }
            ( put o `        }\n` )
        } {}
        = key + key 1
    }
    ( put o `        _ → {}\n    }\n    ^ 0\n}\n` )
}

// a compressed row's conditions, `& ` between them
@ c_cond1 String o String pat String cond → v {
    ? == ( string_len cond ) 0 { ^ v } {}
    : ( Vec String ) cs ( string_split cond `,` )
    ~ c cs {
        : ( Vec String ) lr ( string_split c `!=` )
        : String l ( string_trim ( vec_at [String] lr 0 ) )
        : i r ( num ( string_trim ( vec_at [String] lr 1 ) ) )
        : i ch ( string_get l 0 )
        : ~ i m 0
        : ~ i k 0
        : i n ( string_len pat )
        ~ < k n { ? == ( string_get pat k ) ch { = m | m << 1 - - n 1 k } {} = k + k 1 }
        ( put o ` != & w ` ) ( puti o m ) ( put o ` ` ) ( puti o << r ( low_ch pat ch ) )
    }
}

@ gen_decode Isa isa → String {
    : String o ( string_new )
    ( header o `The decoder: instruction word to operation, compressed to full form.` )
    ( put o `$ §imm.nu§\n\n` )
    ( gen_decode32 o isa )
    ( gen_expand o isa )
    ^ o
}

// ── the interpreter ─────────────────────────────────────────────

// The template: the text up to `@arms` line by line, then after `@end` one
// arm per class, each opened by `@arm CLASS`, or `@arm CLASS far` for the
// form whose target lies on another page.
@ load_template inout Isa isa String text String pre String post → v {
    : ( Vec String ) lines ( string_split text `\n` )
    : ~ i mode 0  // 0 before the arms, 1 after them, 2 in the class arms
    : ~ String cls ( string_new )
    : ~ String acc ( string_new )
    ~ l lines {
        ? ( string_starts_with l `@@` ) { continue } {}
        ? ( string_eq l ( string_from `@arms` ) ) { = mode 1 continue } {}
        ? ( string_eq l ( string_from `@end` ) ) { = mode 2 continue } {}
        ? == mode 0 { ( string_append pre l ) ( put pre `\n` ) continue } {}
        ? == mode 1 { ( string_append post l ) ( put post `\n` ) continue } {}
        ? ( string_starts_with l `@arm ` ) {
            ? > ( string_len cls ) 0 { ( vec_push [Arm] . isa arms @ Arm { ( string_clone cls ) ( string_clone acc ) } ) } {}
            = cls ( string_substr l 5 - ( string_len l ) 5 )
            = acc ( string_new )
            continue
        } {}
        ? > ( string_len ( string_trim l ) ) 0 { ( put2 acc `                ` ( string_data l ) ) ( put acc `\n` ) } {}
    }
    ? > ( string_len cls ) 0 { ( vec_push [Arm] . isa arms @ Arm { ( string_clone cls ) ( string_clone acc ) } ) } {}
}

// Is `want` one of the classes an `@arm` line names?
@ arm_serves String names String want → b {
    : ( Vec String ) each ( string_split names `,` )
    ~ e each { ? ( string_eq e want ) { ^ T } {} }
    ^ F
}

@ find_arm Isa isa String cls b far → i {
    : String want ? far ( string_concat cls ( string_from ` far` ) ) ( string_clone cls )
    : ~ i k 0
    ~ < k ( vec_len [Arm] . isa arms ) { ? ( arm_serves . ( vec_at [Arm] . isa arms k ) cls want ) { ^ k } {} = k + k 1 }
    ^ -1
}

@ put_arm String o String text Row r i code i len → v {
    ( put o `            ` ) ( puti o code ) ( put2 o ` → {  // ` ( string_data . r name ) )
    ? == len 2 { ( put o `, compressed` ) } {}
    ( put o `\n` )
    : ~ String t ( string_replace text `$sem` ( string_data . r sem ) )
    = t ( string_replace t `$len` ? == len 2 `2` `4` )
    : ~ i k 1
    ~ < k ( vec_len [String] . r cls ) {
        : String key ( string_from `$` )
        ( string_push_int key k )
        = t ( string_replace t ( string_data key ) ( string_data ( vec_at [String] . r cls k ) ) )
        = k + k 1
    }
    = t ( string_replace t `$x` `( hg h & >> w0 24 31 )` )
    = t ( string_replace t `$y` `( hg h & >> w0 32 31 )` )
    = t ( string_replace t `$fx` `( hg h + H_F & >> w0 24 31 )` )
    = t ( string_replace t `$fy` `( hg h + H_F & >> w0 32 31 )` )
    = t ( string_replace t `$fz` `( hg h + H_F & >> w0 40 31 )` )
    = t ( string_replace t `$fd` `+ H_F & >> w0 16 31` )
    = t ( string_replace t `$rs1` `& >> w0 24 31` )
    = t ( string_replace t `$rs2` `& >> w0 32 31` )
    = t ( string_replace t `$rs3` `& >> w0 40 31` )
    = t ( string_replace t `$rm` `& >> w0 45 7` )
    = t ( string_replace t `$d` `& >> w0 16 63` )
    = t ( string_replace t `$imm` `w1` )
    ? ( string_contains t `$` ) { ( die `an arm of the template uses an unknown name: ` ( string_data t ) ) } {}
    ( string_append o t )
    ( put o `            }\n` )
}

// May a compressed instruction stand for row k?
@ has_short Isa isa i k → b {
    : String name ( string_clone . ( vec_at [Row] . isa rows k ) name )
    ~ r . isa crows { ? ( string_eq ( vec_at [String] ( words . r sem ) 0 ) name ) { ^ T } {} }
    ^ F
}

// The dispatch codes: 1..n are the operations, then the forms an arm of its
// own is worth: two bytes long (the arm then advances by a constant), and a
// target on another page.
@ gen_exec Isa isa String pre String post String codes → String {
    : String o ( string_new )
    ( header o `The interpreter's loop: isa/interp.tmpl with an arm for every operation.` )
    ( string_append o pre )
    : i n ( vec_len [Row] . isa rows )
    : ~ i code + n 1
    : String shorts ( string_new )
    : String fars ( string_new )
    ( begin_fact shorts `isa_short` `i` )
    ( begin_fact fars `isa_far` `i` )
    : ~ i k 0
    ~ < k n {
        : Row r ( vec_at [Row] . isa rows k )
        : String cls ( string_clone ( vec_at [String] . r cls 0 ) )
        : i a ( find_arm isa cls F )
        ? < a 0 { ( die `the interpreter template has no arm for class ` ( string_data cls ) ) } {}
        : String text ( string_clone . ( vec_at [Arm] . isa arms a ) text )
        ( put_arm o text r + k 1 4 )
        ? ( has_short isa k ) {
            ( put_arm o text r code 2 )
            ( fact shorts + k 1 code )
            = code + code 1
        } {}
        : i fa ( find_arm isa cls T )
        ? >= fa 0 {
            ( put_arm o ( string_clone . ( vec_at [Arm] . isa arms fa ) text ) r code 0 )
            ( fact fars + k 1 code )
            = code + code 1
        } {}
        = k + k 1
    }
    ( string_append o post )
    ( header codes `The dispatch codes of an operation's special forms.` )
    ( put codes `// two bytes long, 0 for none\n` )
    ( end_fact shorts `0` )
    ( string_append codes shorts )
    ( put codes `// its target on another page, 0 for none\n` )
    ( end_fact fars `0` )
    ( string_append codes fars )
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
        ( nurl_eprint ( nurl_str_cat3 `gen: ` ( string_data p ) ` is not what isa/ says; run tools/gen.nu\n` ) )
        ^ F
    } {}
    ?? ( write_file ( string_data p ) ( string_data t ) ) { T _ → { ^ T } F e → { ( die `cannot write ` ( string_data p ) ) ^ F } }
}

@ main → i {
    : ( Vec String ) argv ( env_args_list )
    ? < ( vec_len [String] argv ) 2 { ( nurl_eprint `usage: gen <package root> [--check]\n` ) ^ 2 } {}
    : String root ( string_clone ( vec_at [String] argv 1 ) )
    : b check & > ( vec_len [String] argv ) 2 ( string_eq ( vec_at [String] argv 2 ) ( string_from `--check` ) )
    : ~ Isa isa @ Isa { ( vec_new [Imm] ) ( vec_new [Row] ) ( vec_new [Row] ) ( vec_new [Arm] ) }
    ( load_table isa ( read_text ( path root `isa/rv64gc.isa` ) ) )
    : String pre ( string_new )
    : String post ( string_new )
    ( load_template isa ( read_text ( path root `isa/interp.tmpl` ) ) pre post )
    : ~ b ok T
    ? ! ( emit root `src/gen/imm.nu` ( gen_imms isa ) check ) { = ok F } {}
    ? ! ( emit root `src/gen/ops.nu` ( gen_ops isa ) check ) { = ok F } {}
    ? ! ( emit root `src/gen/decode.nu` ( gen_decode isa ) check ) { = ok F } {}
    : String codes ( string_new )
    ? ! ( emit root `src/gen/exec.nu` ( gen_exec isa pre post codes ) check ) { = ok F } {}
    ? ! ( emit root `src/gen/exec_codes.nu` codes check ) { = ok F } {}
    ^ ? ok 0 1
}
