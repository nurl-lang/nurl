// packages/audio/src/aac.nu — an AAC-LC encoder (ISO/IEC 14496-3).
//
//   ( aac_encoder rate channels kbps )   → !AacEncoder String
//   ( aac_config e )                     → ( Vec u )   the AudioSpecificConfig
//   ( aac_delay e )                      → i   samples a player drops at the start
//   ( aac_push e samples out sizes )     → v   whole access units, as they come
//   ( aac_finish e out sizes )           → v   and those that are left
//   ( aac_adts e size )                  → ( Vec u )   a header, for a bare .aac
//
// Samples are in [-1, 1], interleaved when there are two channels, any number
// at a time: how they are cut up changes nothing. An access unit is 1024 of
// each channel; its bytes go to `out` and their number to `sizes`. What is
// kept is three units' worth of samples, however long the sound is.
//
// Every unit goes through the same steps. Its spectrum is taken in one block,
// or in eight short ones where a sound begins suddenly (aac_mdct.nu,
// aac_psy.nu). Each band gets a threshold: the noise it hides. Two channels
// that are alike in a band are sent as their mean and difference there. Then
// one number, how much more or less noise than that all bands are to have, is
// looked for until the unit has the bits it should (aac_quant.nu). Units that
// are hard get more of them, saved from those that were easy.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/float.nu`
$ `aac_tab.nu`
$ `aac_mdct.nu`
$ `aac_psy.nu`
$ `aac_books.nu`
$ `aac_quant.nu`

// One channel.
: AacVoice {
    ( Vec f ) past  // 3072 samples: the unit's own 2048, and the next 1024
    ( Vec f ) lines
    AacWatch watch
    ( Vec f ) masks  // of the last long block, by band
    AacPart part
}

: AacEncoder {
    i rate
    i channels
    i mean  // bits for a unit
    AacMdct mdct
    AacEar ear
    AacEar ear8  // for short blocks
    AacBooks books
    AacSteps steps
    AacCut whole  // how a long block is cut
    i most8  // bands of a short block that are sent
    ( Vec AacVoice ) voices
    ( Vec i ) alike  // bands sent as mean and difference
    i fill  // samples in the last 1024, of all channels together
    i units  // of 1024 samples taken in
    i sudden  // where sounds begin in the last 2048 samples: a bit for each 128
    i kind  // of the block before
    b fresh  // `masks` are those of the block before
    f ease  // what the unit before came to, as in _aac_fit
    f usual  // bits' worth in a unit, a running mean
    i stock  // bits saved
}

// Up to where there are sounds worth their bits.
@ __ae_reach i kbps → f {
    ? < kbps 48 { ^ + 11000.0 * 250.0 # f - kbps 32 } {}
    ? < kbps 64 { ^ + 15000.0 * 125.0 # f - kbps 48 } {}
    ? < kbps 96 { ^ + 17000.0 * 78.125 # f - kbps 64 } {}
    ^ + 19500.0 * 40.0 # f - kbps 96
}

@ __ae_reached ( Vec i ) at f line f hz → i {
    : ~ i b 1
    ~ & < b - ( vec_len [i] at ) 1 < * line # f ( vec_at [i] at b ) hz { = b + b 1 }
    ^ b
}

@ aac_encoder i rate i channels i kbps → !AacEncoder String {
    ? & & != rate 48000 != rate 44100 != rate 32000 { ^ @ !AacEncoder String { F ( string_from `aac: the sample rate is 32000, 44100 or 48000` ) } } {}
    ? | < channels 1 > channels 2 { ^ @ !AacEncoder String { F ( string_from `aac: one channel or two` ) } } {}
    ? | < kbps * 32 channels > kbps * 160 channels { ^ @ !AacEncoder String { F ( string_from `aac: 32 to 160 kbit/s for each channel` ) } } {}
    : f reach ( __ae_reach / kbps channels )
    : ( Vec i ) at ( _aac_bands rate F )
    : ( Vec i ) at8 ( _aac_bands rate T )
    : i sent ( __ae_reached at / # f rate 2048.0 reach )
    : ( Vec AacVoice ) voices ( vec_new [AacVoice] )
    : ~ i c 0
    ~ < c channels {
        ( vec_push [AacVoice] voices @ AacVoice { ( vec_zeroed [f] 3072 ) ( vec_zeroed [f] 1024 ) ( _aac_watch ) ( vec_zeroed [f] 64 ) ( _aac_part ) } )
        = c + c 1
    }
    : ( Vec i ) one ( vec_new [i] )
    ( vec_push [i] one 1 )
    : i sent8 ( __ae_reached at8 / # f rate 256.0 reach )
    ^ @ !AacEncoder String { T @ AacEncoder {
            rate channels / * * kbps 1000 1024 rate
            ( _aac_mdct ) ( _aac_ear rate 1024 at ) ( _aac_ear rate 128 at8 ) ( _aac_books ) ( _aac_steps )
            @ AacCut { AAC_LONG one sent sent ( _aac_bands rate F ) } sent8
            voices ( vec_zeroed [i] 64 ) 0 0 0 AAC_LONG F 0.0 0.0 0
        } }
}

@ __ae_rate AacEncoder e → i { ^ ? == . e rate 48000 3 ? == . e rate 44100 4 5 }

@ aac_config AacEncoder e → ( Vec u ) {
    : ~ AacBits b @ AacBits { ( vec_new [u] ) 0 0 }
    ( _aac_put b 2 5 )
    ( _aac_put b ( __ae_rate e ) 4 )
    ( _aac_put b . e channels 4 )
    ( _aac_put b 0 3 )
    ^ . b out
}

// A block reaches back over the one before it: the first unit holds 1024
// samples of silence that nobody pushed.
@ aac_delay AacEncoder e → i { ^ 1024 }

@ aac_adts AacEncoder e i size → ( Vec u ) {
    : ~ AacBits b @ AacBits { ( vec_new [u] ) 0 0 }
    ( _aac_put b 4095 12 )
    ( _aac_put b 1 4 )
    ( _aac_put b 1 2 )
    ( _aac_put b ( __ae_rate e ) 4 )
    ( _aac_put b . e channels 4 )
    ( _aac_put b 0 4 )
    ( _aac_put b + size 7 13 )
    ( _aac_put b 2047 11 )
    ( _aac_put b 0 2 )
    ^ . b out
}

// ── Taking samples in ───────────────────────────────────────────────

inline @ __ae_sample f x → f { ^ ? > x 1.0 32768.0 ? < x -1.0 -32768.0 ? & >= x -1.0 <= x 1.0 * x 32768.0 0.0 }

@ aac_push inout AacEncoder e ( Vec f ) samples ( Vec u ) out ( Vec i32 ) sizes → v {
    : ( Slice f ) from ( slice_from_vec [f] samples )
    : i n ( slice_len [f] from )
    : i all * 1024 . e channels
    : ~ i at 0
    ~ < at n {
        : i take ? < - n at - all . e fill - n at - all . e fill
        : ~ i c 0
        ~ < c . e channels {
            : ( Slice f ) to ( slice_from_vec [f] . ( vec_at [AacVoice] . e voices c ) past )
            // the first of these that is this channel's
            : ~ i k % + c - * . e channels 2048 . e fill . e channels
            ~ < k take {
                ( slice_put [f] to + 2048 / + . e fill k . e channels ( __ae_sample ( slice_at [f] from + at k ) ) )
                = k + k . e channels
            }
            = c + c 1
        }
        = . e fill + . e fill take
        = at + at take
        ? == . e fill all { ( __ae_taken e out sizes ) } {}
    }
}

@ aac_finish inout AacEncoder e ( Vec u ) out ( Vec i32 ) sizes → v {
    : i all * 1024 . e channels
    // the last of what was pushed ends in unit `last`
    : i last + . e units ? > . e fill 0 1 0
    ? == last 0 { ^ } {}
    ~ < . e units + last 2 { ( aac_push e ( vec_zeroed [f] - all . e fill ) out sizes ) }
}

// 1024 more samples of each channel are there: code the block before them.
@ __ae_taken inout AacEncoder e ( Vec u ) out ( Vec i32 ) sizes → v {
    = . e fill 0
    = . e units + . e units 1
    : ~ i bits 0
    : ~ i c 0
    ~ < c . e channels {
        : ( Vec f ) past . ( vec_at [AacVoice] . e voices c ) past
        : ~ AacWatch w . ( vec_at [AacVoice] . e voices c ) watch
        = bits | bits ( _aac_sudden w ( slice_window [f] ( slice_from_vec [f] past ) 2048 1024 ) )
        ( vec_update [AacVoice] . e voices c \ inout AacVoice one → v { = . one watch w } )
        = c + c 1
    }
    // bit 0 to 23: the parts of the three units at hand
    = . e sudden | >> . e sudden 8 << bits 16
    ? > . e units 1 { ( __ae_unit e out sizes ) } {}
    = c 0
    ~ < c . e channels {
        : ( Slice f ) past ( slice_from_vec [f] . ( vec_at [AacVoice] . e voices c ) past )
        ( slice_move [f] past 1024 0 2048 )
        = c + c 1
    }
}

// ── One unit ────────────────────────────────────────────────────────

// Where a sound begins among the eight short blocks, as groups of blocks that
// sound alike: those before, the one it begins in, and those after.
@ __ae_groups i part → ( Vec i ) {
    ^ ( _aac_numbers ? == part 0 `1 3 3 1` ? == part 1 `1 1 3 3` ? == part 2 `2 1 3 2` ? == part 3 `3 1 3 1` ? == part 4 `3 1 1 3` ? == part 5 `3 2 1 2` `3 3 1 1` )
}

@ __ae_cut8 AacEncoder e ( Vec i ) groups → AacCut {
    : i each . e most8
    : ( Vec i ) at ( vec_new [i] )
    : ~ i sum 0
    : ~ i g 0
    ~ < g ( vec_len [i] groups ) {
        : ~ i b 0
        ~ < b each {
            ( vec_push [i] at sum )
            = sum + sum * ( vec_at [i] groups g ) - ( vec_at [i] . . e ear8 at + b 1 ) ( vec_at [i] . . e ear8 at b )
            = b + b 1
        }
        = g + g 1
    }
    ( vec_push [i] at sum )
    ^ @ AacCut { AAC_SHORT groups each * each ( vec_len [i] groups ) at }
}

// The lines of one channel, cut into bands, with their energies and masks.
@ __ae_spectrum AacEncoder e AacVoice one AacCut c → v {
    : ( Slice f ) lines ( slice_from_vec [f] . one lines )
    : ( Slice f ) x ( slice_from_vec [f] . . one part x )
    : ( Slice f ) energy ( slice_from_vec [f] . . one part energy )
    : ( Slice f ) mask ( slice_from_vec [f] . . one part mask )
    ( _aac_spectrum . e mdct ( slice_window [f] ( slice_from_vec [f] . one past ) 0 2048 ) . c kind lines )
    ? != . c kind AAC_SHORT {
        : i _n ( slice_copy [f] x lines )
        ( _aac_masks . e ear lines . c n energy mask )
        // What a block hides is taken to grow no faster than by half from one to
        // the next: what is louder than that may begin late in the block.
        : ( Slice f ) old ( slice_from_vec [f] . one masks )
        : ~ i b 0
        ~ < b . c n {
            : f now ( slice_at [f] mask b )
            ? . e fresh {
                : f most * 2.0 ( slice_at [f] old b )
                ? < most now { ( slice_put [f] mask b ? < most * 0.01 now * 0.01 now most ) } {}
            } {}
            ( slice_put [f] old b now )
            = b + b 1
        }
        ^
    } {}
    : ( Vec f ) some ( vec_zeroed [f] 16 )
    : ( Vec f ) hides ( vec_zeroed [f] 16 )
    : ( Slice i ) at ( slice_from_vec [i] . . e ear8 at )
    : ~ i k 0
    ~ < k . c n { ( slice_put [f] energy k 0.0 ) ( slice_put [f] mask k 0.0 ) = k + k 1 }
    : ~ i w 0
    : ~ i g 0
    ~ < g ( vec_len [i] . c groups ) {
        : i many ( vec_at [i] . c groups g )
        : ~ i j 0
        ~ < j many {
            : ( Slice f ) block ( slice_window [f] lines * 128 w 128 )
            ( _aac_masks . e ear8 block . c each ( slice_from_vec [f] some ) ( slice_from_vec [f] hides ) )
            : ~ i b 0
            ~ < b . c each {
                : i to + * g . c each b
                : i wide - ( slice_at [i] at + b 1 ) ( slice_at [i] at b )
                : i _n ( slice_copy [f] ( slice_window [f] x + ( vec_at [i] . c at to ) * j wide wide ) ( slice_window [f] block ( slice_at [i] at b ) wide ) )
                ( slice_put [f] energy to + ( slice_at [f] energy to ) ( vec_at [f] some b ) )
                ( slice_put [f] mask to + ( slice_at [f] mask to ) ( vec_at [f] hides b ) )
                = b + b 1
            }
            = j + j 1
            = w + w 1
        }
        = g + g 1
    }
}

// Send the bands as mean and difference where that says more with less.
@ __ae_alike AacEncoder e AacCut c → i {
    : AacPart l . ( vec_at [AacVoice] . e voices 0 ) part
    : AacPart r . ( vec_at [AacVoice] . e voices 1 ) part
    : ( Slice f ) xl ( slice_from_vec [f] . l x )
    : ( Slice f ) xr ( slice_from_vec [f] . r x )
    : ~ i many 0
    : ~ i b 0
    ~ < b . c n {
        : i from ( vec_at [i] . c at b )
        : i to ( vec_at [i] . c at + b 1 )
        : ~ f mean 0.0
        : ~ f rest 0.0
        : ~ i k from
        ~ < k to {
            : f m * 0.5 + ( slice_at [f] xl k ) ( slice_at [f] xr k )
            : f s * 0.5 - ( slice_at [f] xl k ) ( slice_at [f] xr k )
            = mean + mean * m m
            = rest + rest * s s
            = k + k 1
        }
        : f ml ( vec_at [f] . l mask b )
        : f mr ( vec_at [f] . r mask b )
        // either channel hears the noise of both
        : f hidden * 0.5 ? < ml mr ml mr
        : f apart * ( __ae_over ( vec_at [f] . l energy b ) ml ) ( __ae_over ( vec_at [f] . r energy b ) mr )
        : f together * ( __ae_over mean hidden ) ( __ae_over rest hidden )
        ( vec_put [i] . e alike b 0 )
        ? < together apart {
            ( vec_put [i] . e alike b 1 )
            = many + many 1
            = k from
            ~ < k to {
                : f a ( slice_at [f] xl k )
                : f z ( slice_at [f] xr k )
                ( slice_put [f] xl k * 0.5 + a z )
                ( slice_put [f] xr k * 0.5 - a z )
                = k + k 1
            }
            ( vec_put [f] . l energy b mean )
            ( vec_put [f] . r energy b rest )
            ( vec_put [f] . l mask b hidden )
            ( vec_put [f] . r mask b hidden )
        } {}
        = b + b 1
    }
    ^ many
}

@ __ae_over f energy f mask → f { ^ ? > energy mask / energy mask 1.0 }

@ __ae_unit inout AacEncoder e ( Vec u ) out ( Vec i32 ) sizes → v {
    // The short blocks cover the middle of the block: from the fifth part of its
    // first unit to the fourth of its second, and a little of the one behind,
    // which the block after this one has too.
    : i here & >> . e sudden 4 511
    : i next & >> . e sudden 12 511
    : b after == . e kind AAC_SHORT
    : i kind ? | != here 0 & after != next 0 AAC_SHORT ? != next 0 AAC_START ? after AAC_STOP AAC_LONG
    : AacCut c ? == kind AAC_SHORT
    ( __ae_cut8 e ( __ae_groups ? == here 0 7 ( nurl_ctz # u64 here ) ) )
    @ AacCut { kind . . e whole groups . . e whole each . . e whole n . . e whole at }
    ? == kind AAC_SHORT { = . e fresh F } {}
    : ~ i ch 0
    ~ < ch . e channels { ( __ae_spectrum e ( vec_at [AacVoice] . e voices ch ) c ) = ch + ch 1 }
    = . e fresh != kind AAC_SHORT
    = . e kind kind
    : i two ? == . e channels 2 1 0
    : i alike ? == two 1 ( __ae_alike e c ) 0
    : ~ f entropy 0.0
    = ch 0
    ~ < ch . e channels {
        = entropy + entropy ( _aac_ready . ( vec_at [AacVoice] . e voices ch ) part c . e steps )
        = ch + ch 1
    }
    : b some & > alike 0 < alike . c n
    // everything but steps, books and numbers
    : i fixed + + + + 17 ? == kind AAC_SHORT 15 11 * 11 . e channels * 3 two ? some . c n 0
    ( __ae_search e c - ( __ae_target e entropy ) fixed )
    // ── its bits
    : ~ AacBits o @ AacBits { ( vec_with_cap [u] 1536 ) 0 0 }
    ( _aac_put o two 3 )
    ( _aac_put o 0 4 )
    ? == two 1 {
        ( _aac_put o 1 1 )
        ( _aac_say_cut o c )
        ( _aac_put o ? some 1 ? > alike 0 2 0 2 )
        : ~ i b 0
        ~ & some < b . c n { ( _aac_put o ( vec_at [i] . e alike b ) 1 ) = b + b 1 }
    } {}
    = ch 0
    ~ < ch . e channels {
        ( _aac_write_part o . ( vec_at [AacVoice] . e voices ch ) part c . e books . e steps == two 0 )
        = ch + ch 1
    }
    ( _aac_put o 7 3 )
    ( _aac_align o )
    : i bytes ( vec_len [u] . o out )
    ( vec_extend [u] out . o out )
    ( vec_push [i32] sizes # i32 bytes )
    // what is not used is saved for later, as much as a decoder has room for
    : i room - * 6144 . e channels . e mean
    : i stock - + . e stock . e mean * 8 bytes
    = . e stock ? > stock room room stock
}

// How many bits this unit should have.
@ __ae_target inout AacEncoder e f entropy → i {
    ? <= . e usual 0.0 { = . e usual entropy } {}
    : f ratio ? > . e usual 0.0 / entropy . e usual 1.0
    ? > entropy 100.0 { = . e usual + * 0.95 . e usual * 0.05 entropy } {}
    : f mean # f . e mean
    : i room - * 6144 . e channels . e mean
    : f share ? < ratio 0.6 0.7 ? > ratio 4.0 2.83 ( sqrt * ratio ( sqrt ratio ) )
    // savings are kept a little over half full: what a full store turns away is lost
    : f spare - # f . e stock * 0.6 # f room
    : i want # i + * mean share * ? > spare 0.0 1.6 0.2 spare
    : i most - + . e mean . e stock 8
    : i least / . e mean 4
    ^ ? > want most most ? < want least ? < least most least most want
}

@ __ae_bits AacEncoder e AacCut c f ease → i {
    : ~ i bits 0
    : ~ i ch 0
    ~ < ch . e channels {
        = bits + bits ( _aac_fit . ( vec_at [AacVoice] . e voices ch ) part c . e books . e steps ease )
        = ch + ch 1
    }
    ^ bits
}

// Find the least noise that `target` bits pay for, beginning at what the unit
// before came to, and leave the channels fitted to that.
@ __ae_search inout AacEncoder e AacCut c i target → v {
    : ~ f good AAC_EASE_MOST
    : ~ f bad - AAC_EASE_LEAST 1.0
    : ~ f now . e ease
    : ~ f last AAC_EASE_MOST
    : ~ f step 0.5
    : ~ b found F
    : ~ b more T
    ~ more {
        : i bits ( __ae_bits e c now )
        = last now
        ? <= bits target {
            = good now
            = found T
            ? | >= * 64 bits * 63 target <= now AAC_EASE_LEAST { = more F } {}
        } { = bad now }
        ? < - good bad 0.04 { = more F } {}
        ? more {
            // away from the start in growing steps, then halfway between
            = now ? < bad AAC_EASE_LEAST - good step ? ! found + bad step * 0.5 + good bad
            = step * step 2.0
            ? < now AAC_EASE_LEAST { = now AAC_EASE_LEAST } {}
            ? > now AAC_EASE_MOST { = now AAC_EASE_MOST } {}
        } {}
    }
    ? != last good { : i _bits ( __ae_bits e c good ) } {}
    = . e ease ? > good AAC_EASE_CUT AAC_EASE_CUT good
}
