// image/jpeg_bits.nu — a JPEG scan's bits and Huffman codes.
//
// Entropy-coded data is a run of bits in which every FF byte is followed by
// a stuffed 00; FF and anything else is a marker, where the scan's data
// ends. The reader holds the next `cnt` bits at the bottom of a word and
// takes in four bytes at a time where none of them is FF, one at a time
// elsewhere. Past the data it hands out zeros and counts them, so a scan cut
// short decodes to something, never past the buffer, and can be told
// (`fake`).
//
// A Huffman table is a lookup by the next nine bits (length and symbol in
// one word) with the canonical limits behind it for the longer codes. Behind
// that is one by the next ten, for a code and the bits it asks for together:
// most coefficients are small, and come out of it whole.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: JBits {
    ( Slice u ) data
    i pos  // the next byte to take in; at a marker, its FF
    i acc  // the bits held, the last one taken in at bit 0
    i cnt  // how many of them
    i fake  // zero bits taken in past the data
    i marker  // the marker the data ran into, 0 before that
    b lost  // a restart interval before this one ended early
}

@ jbits_at ( Slice u ) data i pos → JBits { ^ @ JBits { data pos 0 0 0 0 F } }

// One byte at a time, up to a marker, then zeros.
@ __jbits_slow inout JBits b → v {
    ~ <= . b cnt 48 {
        : ~ i c 0
        ? == 0 . b marker {
            = c ( slice_byte . b data . b pos )
            ? >= . b pos ( slice_len [u] . b data ) { = . b marker 217 } {
                ? != c 255 { = . b pos + . b pos 1 } {
                    : i next ( slice_byte . b data + . b pos 1 )
                    ? == next 0 { = . b pos + . b pos 2 } { = . b marker next = c 0 }
                }
            }
        } {}
        ? != 0 . b marker { = . b fake + . b fake 8 } {}
        = . b acc | << . b acc 8 c
        = . b cnt + . b cnt 8
    }
}

// Hold at least 32 bits: a code of up to 16 and the up to 16 bits it asks for.
inline @ jbits_fill inout JBits b → v {
    ? < . b cnt 32 {
        : i p . b pos
        ? & == 0 . b marker <= + p 4 ( slice_len [u] . b data ) {
            : i w ( slice_u32_le . b data p )
            // no byte of w is FF: the complement has no zero byte
            ? == 0 & & - ^^ w 4294967295 16843009 w 2155905152 {
                = . b acc | << . b acc 32 # i ( nurl_bswap32 # u64 w )
                = . b cnt + . b cnt 32
                = . b pos + p 4
            } { ( __jbits_slow b ) }
        } { ( __jbits_slow b ) }
    } {}
}

// Whether bits past the data were used: the zeros are the last ones taken
// in, so any that are no longer held were.
@ jbits_short JBits b → b { ^ | . b lost > . b fake . b cnt }

// …and none are left before a marker that is no restart.
@ jbits_done JBits b → b { ^ & & > . b fake . b cnt != 0 . b marker | < . b marker 208 > . b marker 215 }

// The next n bits, 0 to 16 of them, of those held.
inline @ jbits_take inout JBits b i n → i {
    = . b cnt - . b cnt n
    ^ & >> . b acc & . b cnt 63 - << 1 n 1
}

@ jbits_bit inout JBits b → i {
    ( jbits_fill b )
    ^ ( jbits_take b 1 )
}

// A value of category n: its bits, the lower half of the range negative.
inline @ jbits_signed inout JBits b i n → i {
    ? == n 0 { ^ 0 } {}
    : i v ( jbits_take b n )
    ^ ? < v << 1 - n 1 - v - << 1 n 1 v
}

// Drop what is held and go to the next marker from here. Answers its code,
// or 217 (the end of the image) when there is none; `pos` is at its FF.
@ jbits_to_marker inout JBits b → i {
    = . b cnt 0
    = . b acc 0
    : i n ( slice_len [u] . b data )
    : ~ i p . b pos
    ~ < + p 1 n {
        : i c2 ( slice_byte . b data + p 1 )
        ? & & == 255 ( slice_byte . b data p ) != c2 0 != c2 255 {
            = . b pos p
            = . b marker c2
            ^ c2
        } {}
        = p + p 1
    }
    = . b pos n
    = . b marker 217
    ^ 217
}

// At the end of a restart interval: on past the restart marker, if the data
// has one here. Anything else stays where it is and reads as zeros.
@ jbits_restart inout JBits b → v {
    ? > . b fake . b cnt { = . b lost T } {}
    : i m ( jbits_to_marker b )
    ? & >= m 208 <= m 215 {
        = . b pos + . b pos 2
        = . b marker 0
        = . b fake 0
    } {}
}

// ── Huffman tables ──────────────────────────────────────────────────

// One table's words: 512 of lookup, then for each code length its largest
// code (-1: no code of it) and what to add to a code for its symbol's
// place, then the symbols, then 1024 of the second lookup: 0 for what is not
// within ten bits, or how many bits it takes, 32 times how many places it goes
// on, 1024, and 65536 times the value.
: i JHUFF_MAX 512
: i JHUFF_OFF 529
: i JHUFF_SYM 546
: i JHUFF_WHOLE 802
: i JHUFF_WORDS 1826

// Build table `t` of `tabs` from the 16 counts at `at` in `data` and the
// symbols after them. F when the counts name more codes than there are.
@ jhuff_build ( Slice i32 ) tabs i t ( Slice u ) data i at → b {
    : ( Slice i32 ) h ( slice_window [i32] tabs * t JHUFF_WORDS JHUFF_WORDS )
    : ~ i k 0
    ~ < k JHUFF_WORDS { ( slice_put [i32] h k # i32 0 ) = k + k 1 }
    : ~ i code 0
    : ~ i sym 0
    : ~ i len 1
    ~ <= len 16 {
        : i n ( slice_byte data + at - len 1 )
        ? > + code n << 1 len { ^ F } {}
        ? > + sym n 256 { ^ F } {}
        ( slice_put [i32] h + JHUFF_MAX len # i32 ? > n 0 - + code n 1 -1 )
        ( slice_put [i32] h + JHUFF_OFF len # i32 - sym code )
        = k 0
        ~ < k n {
            : i s ( slice_byte data + + at 16 sym )
            ( slice_put [i32] h + JHUFF_SYM sym # i32 s )
            ? <= len 9 {
                : i first << code - 9 len
                : i many << 1 - 9 len
                : ~ i m 0
                ~ < m many { ( slice_put [i32] h + first m # i32 | << len 8 s ) = m + m 1 }
            } {}
            // (In a table of DC codes the symbol is the size alone.)
            : i size ? < t 4 s & s 15
            : i all + len size
            ? & <= all 10 | > size 0 < t 4 {
                : i first << code - 10 len
                : i many << 1 - 10 len
                : ~ i m 0
                ~ < m many {
                    : i bits >> m - 10 all
                    : i value ? & > size 0 < bits << 1 - size 1 - bits - << 1 size 1 bits
                    ( slice_put [i32] h + + JHUFF_WHOLE first m # i32 | | | << value 16 1024 << + ? < t 4 0 >> s 4 1 5 all )
                    = m + m 1
                }
            } {}
            = code + code 1
            = sym + sym 1
            = k + k 1
        }
        = code << code 1
        = len + len 1
    }
    ^ T
}

// The next symbol by one table's words, -1 when no code matches. Needs 16
// bits held (jbits_fill).
inline @ jhuff_symbol inout JBits b ( Slice i32 ) h → i {
    : i e # i ( slice_at [i32] h & >> . b acc & - . b cnt 9 63 511 )
    ? != e 0 {
        = . b cnt - . b cnt >> e 8
        ^ & e 255
    } {}
    ^ ( __jhuff_long b h )
}

// The word for what comes next, by the second lookup (0: ask jhuff_symbol).
inline @ jhuff_whole JBits b ( Slice i32 ) h → i { ^ # i ( slice_at [i32] h + JHUFF_WHOLE & >> . b acc & - . b cnt 10 63 1023 ) }

@ __jhuff_long inout JBits b ( Slice i32 ) h → i {
    : ~ i len 10
    ~ <= len 16 {
        : i code & >> . b acc & - . b cnt len 63 - << 1 len 1
        ? <= code # i ( slice_at [i32] h + JHUFF_MAX len ) {
            = . b cnt - . b cnt len
            ^ # i ( slice_at [i32] h + JHUFF_SYM & + code # i ( slice_at [i32] h + JHUFF_OFF len ) 255 )
        } {}
        = len + len 1
    }
    ^ -1
}
