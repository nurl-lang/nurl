// packages/dnsd/src/zonefile.nu — a zone from its master file (RFC 1035
// §5): `$ORIGIN`, `$TTL` (RFC 2308 §4), parentheses, comments, quoted
// strings, `\X` and `\DDD`, records of the types of rdata.nu, and any type
// as `TYPE<n>` and any data as `\# <length> <hex>` (RFC 3597).
//
// The text is one Vec of bytes. Every step of the reader takes at least one
// byte of it, and no byte in it can stop the program: what is not a zone is
// an error with its line.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/net/dnswire.nu`
$ `nums.nu`
$ `build.nu`

// ── the text as words ───────────────────────────────────────────

: i K_NONE -1  // no word yet
: i K_END 0  // the end of the text
: i K_LINE 1  // the end of an entry
: i K_BLANK 2  // white space at the start of an entry
: i K_WORD 3
: i K_QUOTED 4  // a quoted string, without its quotes
: i K_ERR 5  // L_ERR says what

// What the reader knows is one Vec of numbers, `l`, with these slots.
: i L_POS 0  // the next byte to read
: i L_LINE 1
: i L_PAREN 2  // how many parentheses are open
: i L_FRESH 3  // 1 at the start of an entry
: i L_KIND 4  // the word read last,
: i L_AT 5  // where it starts
: i L_END 6  // and ends in the text
: i L_ERR 7  // E_*: why the reader stopped
: i L_TTL 8  // of the entry being read, -1 when it gives none
: i L_TYPE 9
: i L_DFLT 10  // $TTL, or -1
: i L_LAST 11  // the TTL given last, or -1
: i L_PRE 12  // of the data being read: its bytes before the first name,
: i L_NAME 13  // and the nodes of its names, -1 for none
: i L_NAME2 14
: i L_OWNER 15  // the node of the last owner, -1 before the first
: i L_WLINE 16  // the line of the word read last

@ lex_new → ( Vec i ) {
    : ( Vec i ) l ( vec_new [i] )
    ( zeros l 17 )
    ( put l L_LINE 1 )
    ( put l L_FRESH 1 )
    ( put l L_DFLT -1 )
    ( put l L_LAST -1 )
    ( put l L_OWNER -1 )
    ^ l
}

// No code point below a space but tab, CR and LF belongs in a zone file.
@ _is_space i c → b { ^ | | == c 32 == c 9 == c 13 }

@ _ends_word i c → b { ^ | | | | < c 33 == c 59 == c 40 == c 41 == c 34 }

@ _fail ( Vec i ) l i e → i {
    ( put l L_ERR ? == ( num l L_ERR ) E_NONE e ( num l L_ERR ) )
    ^ K_ERR
}

@ _step ( Vec i ) l i n → v { ( put l L_POS + ( num l L_POS ) n ) }

// The word from `at` to `end` was read; the next begins at `pos`.
@ _word_read ( Vec i ) l i at i end i pos i kind → i {
    ( put l L_AT at )
    ( put l L_END end )
    ( put l L_POS pos )
    ( put l L_WLINE ( num l L_LINE ) )
    ^ kind
}

// Where the quoted string whose first byte is at `from` ends, or -1. Any
// byte can stand in it, a line's end too (RFC 1035 §5.1).
@ _quote_end ( Vec u ) t i from → i {
    : ~ i k from
    ~ T {
        : i c ( dns_byte t k )
        ? < c 0 { ^ -1 } {}
        ? == c 34 { ^ k } {}
        ? & == c 92 < ( dns_byte t + k 1 ) 32 { ^ -1 } {}
        = k + k ? == c 92 2 1
    }
    ^ -1
}

// Where the word at `k` ends, or -1 for a backslash with nothing after it.
@ _word_end ( Vec u ) t i from → i {
    : ~ i k from
    ~ ! ( _ends_word ( dns_byte t k ) ) {
        : b esc == ( dns_byte t k ) 92
        ? & esc < ( dns_byte t + k 1 ) 32 { ^ -1 } {}
        = k + k ? esc 2 1
    }
    ^ k
}

@ _lex_word ( Vec u ) t ( Vec i ) l → i {
    : i at ( num l L_POS )
    : i end ( _word_end t at )
    ? <= end at { ^ ( _fail l ? < end 0 E_ESCAPE E_CONTROL ) } {}
    ^ ( _word_read l at end end K_WORD )
}

@ _lex_quoted ( Vec u ) t ( Vec i ) l → i {
    : i at + ( num l L_POS ) 1
    : i end ( _quote_end t at )
    ? < end 0 { ^ ( _fail l E_QUOTE ) } {}
    : i kind ( _word_read l at end + end 1 K_QUOTED )
    ( put l L_LINE + ( num l L_LINE ) ( _lines t at end ) )
    ^ kind
}

// How many lines end between `at` and `end`.
@ _lines ( Vec u ) t i at i end → i {
    : ~ i n 0
    : ~ i k at
    ~ < k end {
        ? == ( dns_byte t k ) 10 { = n + n 1 } {}
        = k + k 1
    }
    ^ n
}

@ _lex_line ( Vec i ) l → i {
    ( _step l 1 )
    ( put l L_LINE + ( num l L_LINE ) 1 )
    : b open > ( num l L_PAREN ) 0
    ( put l L_FRESH ? open 0 1 )
    ^ ? open K_NONE K_LINE
}

@ _lex_comment ( Vec u ) t ( Vec i ) l → i {
    : ~ i k ( num l L_POS )
    ~ & >= ( dns_byte t k ) 0 != ( dns_byte t k ) 10 { = k + k 1 }
    ( put l L_POS k )
    ^ K_NONE
}

// A parenthesis: 1 opens, -1 closes.
@ _lex_paren ( Vec i ) l i by → i {
    ( _step l 1 )
    : i n + ( num l L_PAREN ) by
    ( put l L_PAREN n )
    ^ ? < n 0 ( _fail l E_PAREN ) K_NONE
}

@ _lex_space ( Vec i ) l b head → i { ( _step l 1 ) ^ ? head K_BLANK K_NONE }

// The next thing in the text, whose first byte is `c`: a word's kind, or
// K_NONE when it was none (white space, a comment, a parenthesis).
@ _lex_one ( Vec u ) t ( Vec i ) l i c b head → i {
    ? ! ( _ends_word c ) { ^ ( _lex_word t l ) } {}
    ? ( _is_space c ) { ^ ( _lex_space l head ) } {}
    ? == c 10 { ^ ( _lex_line l ) } {}
    ? == c 59 { ^ ( _lex_comment t l ) } {}
    ? == c 34 { ^ ( _lex_quoted t l ) } {}
    ? == c 40 { ^ ( _lex_paren l 1 ) } {}
    ? == c 41 { ^ ( _lex_paren l -1 ) } {}
    ? >= c 0 { ^ ( _fail l E_CONTROL ) } {}
    ^ ? > ( num l L_PAREN ) 0 ( _fail l E_PAREN ) K_END
}

// The next word, and its kind.
@ lex_next ( Vec u ) t ( Vec i ) l → i {
    : ~ i k ? == ( num l L_ERR ) E_NONE K_NONE K_ERR
    ~ == k K_NONE {
        : b head == ( num l L_FRESH ) 1
        ( put l L_FRESH 0 )
        = k ( _lex_one t l ( dns_byte t ( num l L_POS ) ) head )
    }
    ( put l L_KIND k )
    ^ k
}

// Is the word read last `text`, without regard to case?
@ word_is ( Vec u ) t ( Vec i ) l s text → b {
    : ( Slice u ) v ( slice_of_str text )
    : i n ( slice_len [u] v )
    : i at ( num l L_AT )
    ? != n - ( num l L_END ) at { ^ F } {}
    : ~ i k 0
    ~ < k n {
        ? != ( dns_fold ( dns_byte t + at k ) ) ( dns_fold ( slice_byte v k ) ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

@ _digit i c → i { ^ ? & >= c 48 <= c 57 - c 48 -1 }

// The bytes from `at` to `end` as a decimal number of at most `max`; -1
// when they are none.
@ number ( Vec u ) t i at i end i max → i {
    ? | >= at end > - end at 10 { ^ -1 } {}
    : ~ i n 0
    : ~ i k at
    ~ < k end {
        : i d ( _digit ( dns_byte t k ) )
        ? < d 0 { ^ -1 } {}
        = n + * n 10 d
        = k + k 1
    }
    ^ ? > n max -1 n
}

@ _unit i c → i {
    : i u ( dns_fold c )
    ? == u 119 { ^ 604800 } {}
    ? == u 100 { ^ 86400 } {}
    ? == u 104 { ^ 3600 } {}
    ? == u 109 { ^ 60 } {}
    ? == u 115 { ^ 1 } {}
    ^ 0
}

: i TTL_MAX 0x7FFFFFFF  // RFC 2181 §8

// The word read last as a TTL: seconds, or parts with a unit (`1h30m`). -1
// when it is none, -2 when it is one that is too large.
@ ttl_of ( Vec u ) t ( Vec i ) l → i {
    : i end ( num l L_END )
    : ~ i k ( num l L_AT )
    ? < ( _digit ( dns_byte t k ) ) 0 { ^ -1 } {}
    : ~ i sum 0
    : ~ i n 0
    : ~ i digits 0
    ~ < k end {
        : i c ( dns_byte t k )
        : i d ( _digit c )
        ? >= d 0 {
            = n + * n 10 d
            = digits + digits 1
            ? > n TTL_MAX { ^ -2 } {}
        } {
            : i u ( _unit c )
            ? | == u 0 == digits 0 { ^ -1 } {}
            = sum + sum * n u
            = n 0
            = digits 0
            ? > sum TTL_MAX { ^ -2 } {}
        }
        = k + k 1
    }
    = sum + sum n
    ^ ? > sum TTL_MAX -2 sum
}

// ── names and strings ───────────────────────────────────────────

// The byte an escape at `k` (its backslash) stands for: `\DDD` or `\X`; -1
// when it is none.
@ escaped ( Vec u ) t i k → i {
    : i a ( dns_byte t + k 1 )
    : i d1 ( _digit a )
    ? < d1 0 { ^ ? < a 32 -1 a } {}
    : i d2 ( _digit ( dns_byte t + k 2 ) )
    : i d3 ( _digit ( dns_byte t + k 3 ) )
    ? | < d2 0 < d3 0 { ^ -1 } {}
    : i n + + * d1 100 * d2 10 d3
    ^ ? > n 255 -1 n
}

// How many bytes the escape at `k` takes.
@ escape_len ( Vec u ) t i k → i { ^ ? >= ( _digit ( dns_byte t + k 1 ) ) 0 4 2 }

@ append_bytes ( Vec u ) to ( Vec u ) from → v { ( copy_bytes from 0 ( vec_len [u] from ) to ) }

// The word read last as a name in wire form into `nm`, a relative one with
// `origin` (a name in wire form; empty: none is known) after it. Is it one?
@ name_of ( Vec u ) t ( Vec i ) l ( Vec u ) origin ( Vec u ) nm → b {
    ( vec_clear [u] nm )
    : i at ( num l L_AT )
    : i end ( num l L_END )
    : i n - end at
    ? & == n 1 == ( dns_byte t at ) 64 {
        ( append_bytes nm origin )
        ^ > ( vec_len [u] nm ) 0
    } {}
    ? & == n 1 == ( dns_byte t at ) 46 { ( vec_push [u] nm 0 ) ^ T } {}
    : ~ i k at
    : ~ i start 0  // where the label being read has its length byte
    ( vec_push [u] nm 0 )
    ~ < k end {
        : i c ( dns_byte t k )
        ? == c 46 {
            : i len - - ( vec_len [u] nm ) start 1
            ? | == len 0 > len 63 { ^ F } {}
            : b _s ( vec_set [u] nm start # u len )
            = start ( vec_len [u] nm )
            ( vec_push [u] nm 0 )
            = k + k 1
        } {
            : i b ? == c 92 ( escaped t k ) c
            ? < b 0 { ^ F } {}
            ( vec_push [u] nm # u b )
            = k + k ? == c 92 ( escape_len t k ) 1
        }
        ? > ( vec_len [u] nm ) 255 { ^ F } {}
    }
    // a word past its end: an escape cut short by it
    ? > k end { ^ F } {}
    : i len - - ( vec_len [u] nm ) start 1
    ? == len 0 { ^ T } {}  // the last dot: the name is whole
    ? | > len 63 == ( vec_len [u] origin ) 0 { ^ F } {}
    : b _s ( vec_set [u] nm start # u len )
    ( append_bytes nm origin )
    ^ <= ( vec_len [u] nm ) 255
}

// The word read last as bytes at the end of `out`, its escapes read. How
// many, or -1.
@ bytes_of ( Vec u ) t ( Vec i ) l ( Vec u ) out → i {
    : i end ( num l L_END )
    : ~ i k ( num l L_AT )
    : ~ i n 0
    ~ < k end {
        : i c ( dns_byte t k )
        : i b ? == c 92 ( escaped t k ) c
        ? < b 0 { ^ -1 } {}
        ( vec_push [u] out # u b )
        = n + n 1
        = k + k ? == c 92 ( escape_len t k ) 1
    }
    ^ ? > k end -1 n
}
