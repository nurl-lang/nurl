// packages/audio/src/aac_books.nu — what a band of whole numbers costs in each
// of the Huffman books, and how it is written in one.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `aac_tab.nu`

// Bits, the highest first.
: AacBits { ( Vec u ) out i held i n }

@ _aac_put inout AacBits b i x i n → v {
    = . b held | << . b held n x
    = . b n + . b n n
    ~ >= . b n 8 {
        = . b n - . b n 8
        ( vec_push [u] . b out # u & >> . b held . b n 255 )
    }
    = . b held & . b held - << 1 . b n 1
}

// Zeros up to a whole byte.
@ _aac_align inout AacBits b → v { ? > . b n 0 { ( _aac_put b 0 - 8 . b n ) } {} }

: AacBooks {
    ( Vec ( Vec i ) ) words  // the books 1 to 11, words times 32 plus lengths
    // for the books 1 and 2, 3 and 4 and so on the two lengths, signs
    // included: the first, and the second times 65536; of 11 its own
    ( Vec ( Vec i ) ) both
    ( Vec i ) scale
}

// How many of the numbers behind place `at` of a book are not 0: they have
// a sign behind the word.
@ __ab_signs i book i at → i {
    ? | == book 1 | == book 2 | == book 5 == book 6 { ^ 0 } {}
    ? < book 5 { ^ + + + ? > / at 27 0 1 0 ? > % / at 9 3 0 1 0 ? > % / at 3 3 0 1 0 ? > % at 3 0 1 0 } {}
    : i side ? < book 9 8 ? < book 11 13 17
    ^ + ? > / at side 0 1 0 ? > % at side 0 1 0
}

@ _aac_books → AacBooks {
    : ( Vec ( Vec i ) ) words ( vec_new [( Vec i )] )
    : ~ i k 1
    ~ < k 12 { ( vec_push [( Vec i )] words ( _aac_book k ) ) = k + k 1 }
    : ( Vec ( Vec i ) ) both ( vec_new [( Vec i )] )
    = k 1
    ~ < k 12 {
        : ( Vec i ) a ( vec_at [( Vec i )] words - k 1 )
        : ( Vec i ) z ( vec_at [( Vec i )] words ? < k 11 k 10 )
        : ( Vec i ) sum ( vec_new [i] )
        : ~ i j 0
        ~ < j ( vec_len [i] a ) {
            : i signs ( __ab_signs k j )
            ( vec_push [i] sum | + & ( vec_at [i] a j ) 31 signs << + & ( vec_at [i] z j ) 31 signs 16 )
            = j + j 1
        }
        ( vec_push [( Vec i )] both sum )
        = k + k 2
    }
    ^ @ AacBooks { words both ( _aac_scale_book ) }
}

inline @ _aac_size i v → i { ^ ? < v 0 - 0 v v }

// So many bits more for a number of 16 and up in book 11: a run of ones, a
// zero, and all but its highest bit.
inline @ __ab_beyond i v → i { ^ ? < v 16 0 - * 2 - 63 ( nurl_clz # u64 v ) 3 }

: i AAC_NEVER 1000000

// The lengths of `q`, none of them larger than `most`, in all books, 0 to 11,
// into `cost`; AAC_NEVER where a book cannot hold them, or is not worth trying.
@ _aac_cost AacBooks t ( Slice i32 ) q i most ( Slice i32 ) cost → v {
    : ~ i k 0
    ~ < k 12 { ( slice_put [i32] cost k # i32 AAC_NEVER ) = k + k 1 }
    ? == most 0 { ( slice_put [i32] cost 0 0 ) ^ } {}
    : i n ( slice_len [i32] q )
    : i first ? < most 2 1 ? < most 3 3 ? < most 5 5 ? < most 8 7 ? < most 13 9 11
    : ~ i book first
    ~ & < book 12 < book + first 4 {
        : ( Slice i ) len ( slice_from_vec [i] ( vec_at [( Vec i )] . t both >> book 1 ) )
        : ~ i sum 0
        ? < book 5 {
            ? == book 1 {
                = k 0
                ~ < k n {
                    = sum + sum ( slice_at [i] len + + + * 27 # i ( slice_at [i32] q k ) * 9 # i ( slice_at [i32] q + k 1 ) * 3 # i ( slice_at [i32] q + k 2 ) + # i ( slice_at [i32] q + k 3 ) 40 )
                    = k + k 4
                }
            } {
                = k 0
                ~ < k n {
                    = sum + sum ( slice_at [i] len + + + * 27 ( _aac_size # i ( slice_at [i32] q k ) ) * 9 ( _aac_size # i ( slice_at [i32] q + k 1 ) ) * 3 ( _aac_size # i ( slice_at [i32] q + k 2 ) ) ( _aac_size # i ( slice_at [i32] q + k 3 ) ) )
                    = k + k 4
                }
            }
        } {
            : i side ? == book 5 9 ? == book 7 8 ? == book 9 13 17
            = k 0
            ~ < k n {
                : i a # i ( slice_at [i32] q k )
                : i z # i ( slice_at [i32] q + k 1 )
                ? == book 5 { = sum + sum ( slice_at [i] len + + * 9 a z 40 ) } {
                    : i u ( _aac_size a )
                    : i v ( _aac_size z )
                    ? == book 11 {
                        = sum + + + sum ( slice_at [i] len + * 17 ? > u 16 16 u ? > v 16 16 v ) ( __ab_beyond u ) ( __ab_beyond v )
                    } { = sum + sum ( slice_at [i] len + * side u v ) }
                }
                = k + k 2
            }
        }
        ( slice_put [i32] cost book # i32 & sum 65535 )
        ? < book 11 { ( slice_put [i32] cost + book 1 # i32 >> sum 16 ) } {}
        = book + book 2
    }
}

@ __ab_word inout AacBits b ( Slice i ) words i at → v {
    : i w ( slice_at [i] words at )
    ( _aac_put b >> w 5 & w 31 )
}

@ __ab_sign inout AacBits b i v → v { ? != v 0 { ( _aac_put b ? < v 0 1 0 1 ) } {} }

@ __ab_escape inout AacBits b i v → v {
    ? < v 16 { ^ } {}
    : i high - 63 ( nurl_clz # u64 v )
    ( _aac_put b - << 1 - high 3 2 - high 3 )
    ( _aac_put b - v << 1 high high )
}

// Write `q` in a book.
@ _aac_write inout AacBits b AacBooks t i book ( Slice i32 ) q → v {
    : ( Slice i ) words ( slice_from_vec [i] ( vec_at [( Vec i )] . t words - book 1 ) )
    : i n ( slice_len [i32] q )
    : b signed | == book 1 | == book 2 | == book 5 == book 6
    : ~ i k 0
    ? < book 5 {
        ~ < k n {
            : ~ i at 0
            : ~ i j 0
            ~ < j 4 {
                : i v # i ( slice_at [i32] q + k j )
                = at + * 3 at ? signed + v 1 ( _aac_size v )
                = j + j 1
            }
            ( __ab_word b words at )
            = j 0
            ~ & ! signed < j 4 { ( __ab_sign b # i ( slice_at [i32] q + k j ) ) = j + j 1 }
            = k + k 4
        }
        ^
    } {}
    : i side ? < book 7 9 ? < book 9 8 ? < book 11 13 17
    ~ < k n {
        : i a # i ( slice_at [i32] q k )
        : i z # i ( slice_at [i32] q + k 1 )
        : i u ( _aac_size a )
        : i v ( _aac_size z )
        ? signed { ( __ab_word b words + + * 9 a z 40 ) } {
            ( __ab_word b words + * side ? > u 16 16 u ? > v 16 16 v )
            ( __ab_sign b a )
            ( __ab_sign b z )
            ( __ab_escape b u )
            ( __ab_escape b v )
        }
        = k + k 2
    }
}
