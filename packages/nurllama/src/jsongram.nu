// packages/nurllama/src/jsongram.nu — a JSON prefix automaton, for
// generation constrained to JSON (OpenAI's response_format).
//
//   : ~ JG g ( jg_new obj_only )     obj_only: the value must be an object
//   ( jg_feed g byte ) → b          F: the byte cannot continue valid JSON
//   ( jg_accepts g bytes ) → b      whether all of `bytes` could follow (g unchanged)
//   ( jg_complete g ) → b           a whole value has been read
//
// One byte at a time, RFC 8259's grammar: a stack of the open objects and
// arrays, and where in a value the text is. A string takes any byte but a
// raw control character (UTF-8 passes as it comes); outside strings only
// JSON's own ASCII. White space between tokens is capped (JG_WS_MAX in a
// row): a constrained model can otherwise pad forever.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: i JG_VALUE 0  // a value is due (white space first is fine)
: i JG_STR 1  // inside a string
: i JG_NUM 2  // inside a number (sub-state in `num`)
: i JG_LIT 3  // inside true / false / null
: i JG_OBJ0 4  // after `{`: a key or `}`
: i JG_KEY 5  // after `,` in an object: a key
: i JG_COLON 6  // after a key: `:`
: i JG_AFTER 7  // after a value in a container: `,` or its close
: i JG_ARR0 8  // after `[`: a value or `]`
: i JG_DONE 9  // the top-level value is whole

: i JG_WS_MAX 48

: JG {
    ( Vec i ) st  // the open containers: 1 object, 2 array
    i mode
    i num  // a number: 0 after `-`, 1 a lone 0, 2 integer digits, 3 after `.`, 4 fraction digits, 5 after e, 6 after its sign, 7 exponent digits
    i lit  // the literal: 0 true, 1 false, 2 null
    i lpos  // bytes of it read
    b esc  // a string's backslash
    i hex  // \u hex digits still due
    b key  // the string is an object's key
    b obj_only
    i ws  // white space in a row
    b begun  // a byte of the value has been read (no white space before it)
}

@ jg_new b obj_only → JG { ^ @ JG { ( vec_new [i] ) JG_VALUE 0 0 0 F 0 F obj_only 0 F } }

@ __jg_clone JG g → JG {
    ^ @ JG { ( vec_clone [i] . g st ) . g mode . g num . g lit . g lpos . g esc . g hex . g key . g obj_only . g ws . g begun }
}

@ __jg_is_ws i c → b { ^ | | | == c 32 == c 10 == c 13 == c 9 }

@ __jg_digit i c → b { ^ & >= c 48 <= c 57 }

@ __jg_lit_byte i lit i k → i {
    ? == lit 0 { ^ ( nurl_str_get `true` k ) } {}
    ? == lit 1 { ^ ( nurl_str_get `false` k ) } {}
    ^ ( nurl_str_get `null` k )
}

@ __jg_lit_len i lit → i { ^ ? == lit 1 5 4 }

// A value has ended: back in its container (or the document is whole).
@ __jg_value_done inout JG g → v {
    = . g mode ? == ( vec_len [i] . g st ) 0 JG_DONE JG_AFTER
}

// The start of a value at byte `c`; F when `c` cannot start one.
@ __jg_start_value inout JG g i c → b {
    : b top == ( vec_len [i] . g st ) 0
    ? & . g obj_only top { ? != c 123 { ^ F } {} } {}
    ? == c 123 { ( vec_push [i] . g st 1 ) = . g mode JG_OBJ0 ^ T } {}
    ? == c 91 { ( vec_push [i] . g st 2 ) = . g mode JG_ARR0 ^ T } {}
    ? == c 34 { = . g mode JG_STR = . g key F = . g esc F = . g hex 0 ^ T } {}
    ? == c 45 { = . g mode JG_NUM = . g num 0 ^ T } {}
    ? == c 48 { = . g mode JG_NUM = . g num 1 ^ T } {}
    ? ( __jg_digit c ) { = . g mode JG_NUM = . g num 2 ^ T } {}
    ? == c 116 { = . g mode JG_LIT = . g lit 0 = . g lpos 1 ^ T } {}
    ? == c 102 { = . g mode JG_LIT = . g lit 1 = . g lpos 1 ^ T } {}
    ? == c 110 { = . g mode JG_LIT = . g lit 2 = . g lpos 1 ^ T } {}
    ^ F
}

// `,` `}` `]` after a value in a container.
@ __jg_after inout JG g i c → b {
    : i n ( vec_len [i] . g st )
    ? == n 0 { ^ F } {}
    : i top ( vec_at [i] . g st - n 1 )
    ? == c 44 { = . g mode ? == top 1 JG_KEY JG_VALUE ^ T } {}
    ? | & == c 125 == top 1 & == c 93 == top 2 {
        : ?i _p ( vec_pop [i] . g st )
        ( __jg_value_done g )
        ^ T
    } {}
    ^ F
}

@ jg_feed inout JG g i c → b {
    : i m . g mode
    ? == m JG_STR {
        ? . g esc {
            = . g esc F
            ? == c 117 { = . g hex 4 ^ T } {}
            ^ | | | | | | | == c 34 == c 92 == c 47 == c 98 == c 102 == c 110 == c 114 == c 116
        } {}
        ? > . g hex 0 {
            ? | | ( __jg_digit c ) & >= c 97 <= c 102 & >= c 65 <= c 70 { = . g hex - . g hex 1 ^ T } {}
            ^ F
        } {}
        ? == c 92 { = . g esc T ^ T } {}
        ? == c 34 {
            ? . g key { = . g mode JG_COLON } { ( __jg_value_done g ) }
            = . g ws 0
            ^ T
        } {}
        ^ >= c 32
    } {}
    ? == m JG_NUM {
        : i s . g num
        : b d ( __jg_digit c )
        ? == s 0 { ? == c 48 { = . g num 1 ^ T } {} ? d { = . g num 2 ^ T } {} ^ F } {}
        ? & d == s 2 { ^ T } {}
        ? & d | == s 3 == s 4 { = . g num 4 ^ T } {}
        ? & d | | == s 5 == s 6 == s 7 { = . g num 7 ^ T } {}
        ? & == c 46 | == s 1 == s 2 { = . g num 3 ^ T } {}
        ? & | == c 101 == c 69 | | == s 1 == s 2 == s 4 { = . g num 5 ^ T } {}
        ? & | == c 43 == c 45 == s 5 { = . g num 6 ^ T } {}
        // the number has ended (only where it may): the byte is what follows it
        ? | | | == s 1 == s 2 == s 4 == s 7 {} { ^ F }
        ( __jg_value_done g )
        ^ ( jg_feed g c )
    } {}
    ? == m JG_LIT {
        ? != c ( __jg_lit_byte . g lit . g lpos ) { ^ F } {}
        = . g lpos + . g lpos 1
        ? == . g lpos ( __jg_lit_len . g lit ) { ( __jg_value_done g ) } {}
        ^ T
    } {}
    // between tokens (none before the value: a constrained model that would
    // rather write prose otherwise pads the start)
    ? ( __jg_is_ws c ) {
        ? . g begun {} { ^ F }
        = . g ws + . g ws 1
        ^ <= . g ws JG_WS_MAX
    } {}
    = . g ws 0
    = . g begun T
    ? == m JG_VALUE { ^ ( __jg_start_value g c ) } {}
    ? == m JG_ARR0 {
        ? == c 93 {
            : ?i _p ( vec_pop [i] . g st )
            ( __jg_value_done g )
            ^ T
        } {}
        ^ ( __jg_start_value g c )
    } {}
    ? | == m JG_OBJ0 == m JG_KEY {
        ? == c 34 { = . g mode JG_STR = . g key T = . g esc F = . g hex 0 ^ T } {}
        ? & == m JG_OBJ0 == c 125 {
            : ?i _p ( vec_pop [i] . g st )
            ( __jg_value_done g )
            ^ T
        } {}
        ^ F
    } {}
    ? == m JG_COLON { ? == c 58 { = . g mode JG_VALUE ^ T } {} ^ F } {}
    ? == m JG_AFTER { ^ ( __jg_after g c ) } {}
    // JG_DONE: only the white space above
    ^ F
}

// Whether `bytes` could all follow what has been read.
@ jg_accepts JG g ( Vec u ) bytes → b {
    : ~ JG t ( __jg_clone g )
    : ~ i k 0
    ~ < k ( vec_len [u] bytes ) {
        ? ( jg_feed t # i ( vec_at [u] bytes k ) ) {} { ^ F }
        = k + k 1
    }
    ^ T
}

// A whole value has been read: the document may end here. (A top-level
// number never ends by itself; obj_only rules that one out anyway.)
@ jg_complete JG g → b { ^ == . g mode JG_DONE }
