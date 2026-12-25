// packages/video/tests/fuzz.nu — damaged and hostile files, in process.
//
//   fuzz <iterations> <seed> <keep-dir> <file> …
//
// Each round takes one of the files, damages it a few times and does with
// it what a program would: opens it, walks its packets, decodes from the
// start, asks for frames spread over it and for one in the middle, and
// turns one into a picture. Nothing may crash, hang or take time or memory
// out of proportion to the input. A panic is caught and counts as a crash;
// memory errors and leaks are the sanitizers' to find (build it with
// NURL_SAN=1). An input that failed is written to <keep-dir>, to become a
// regression file.
//
// The damage knows the formats. Most rounds find a field — a chunk's or a
// box's size or name, a count, an entry of a table, by walking the file as
// its format nests — and give it a value that has broken parsers before;
// the others flip bits, cut, repeat or swap stretches. In H.264 the damage
// goes into the NAL units: their first bytes, where the headers are, their
// kind, a stretch in the middle, or one unit put where another was.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/panic.nu`
$ `stdlib/std/rng.nu`
$ `deps/image/src/core.nu`
$ `../src/err.nu`
$ `../src/timebase.nu`
$ `../src/source.nu`
$ `../src/demux.nu`
$ `../src/mp4.nu`
$ `../src/mkv.nu`
$ `../src/probe.nu`
$ `../src/frame.nu`
$ `../src/decode.nu`
$ `../src/reader.nu`
$ `../src/convert.nu`
$ `../src/video.nu`

// ── Damage ──────────────────────────────────────────────────────────

// Where the fields worth breaking are: byte offsets of 4-byte numbers and
// names, by the container's own nesting.
@ fields ( Slice u ) d → ( Vec i ) {
    : ( Vec i ) at ( vec_new [i] )
    ? == ( _vd_be32 d 0 ) ( _vd_fourcc `RIFF` ) { ( riff_fields d at ) } {}
    ? ( vid_is_mp4 d ) { ( box_fields d at 0 ( slice_len [u] d ) ) } {}
    ? ( vid_is_mkv d ) { ( ebml_fields d at 0 ( slice_len [u] d ) ) } {}
    ^ at
}

// The bytes of a number that says its own length, 0 when it is not one.
@ num_width ( Slice u ) d i p → i {
    : i first ( slice_byte d p )
    ? == first 0 { ^ 0 } {}
    : ~ i n 1
    ~ == 0 & first >> 256 n { = n + n 1 }
    ^ n
}

// Every element's ID, size and first bytes, and those of what it holds.
@ ebml_fields ( Slice u ) d ( Vec i ) at i from i end → v {
    : ~ i p from
    ~ & < + p 2 end < ( vec_len [i] at ) 4000 {
        : i w ( num_width d p )
        ? | == w 0 > w 4 { ^ } {}
        : ~ i id 0
        : ~ i k 0
        ~ < k w { = id | << id 8 ( slice_byte d + p k ) = k + k 1 }
        : i sw ( num_width d + p w )
        ? == sw 0 { ^ } {}
        : ~ i size & ( slice_byte d + p w ) - >> 256 sw 1
        = k 1
        ~ < k sw { = size | << size 8 ( slice_byte d + + p w k ) = k + k 1 }
        ( vec_push [i] at p )
        ( vec_push [i] at + p w )
        : i body + + p w sw
        : i to ? | < size 0 > size - end body end + body size
        ( vec_push [i] at body )
        ? ( ebml_holds id ) { ( ebml_fields d at body to ) } { ( vec_push [i] at + body 4 ) }
        = p to
    }
}

@ ebml_holds i id → b {
    // Segment, SeekHead, Seek, Info, Tracks, TrackEntry, Cluster, BlockGroup
    ? | | == id 408125543 == id 290298740 | == id 19899 == id 357149030 { ^ T } {}
    ? | | == id 374648427 == id 174 | == id 524531317 == id 160 { ^ T } {}
    // Video, Audio, Colour, the encodings, Cues, CuePoint, CueTrackPositions
    ? | | == id 224 == id 225 | == id 21936 == id 28032 { ^ T } {}
    ? | | == id 25152 == id 20532 | == id 475249515 == id 187 { ^ T } {}
    ^ == id 183
}

// Boxes that hold boxes, and how many bytes they have before the first.
@ box_head i name → i {
    ? | | == name ( _vd_fourcc `moov` ) == name ( _vd_fourcc `trak` ) | == name ( _vd_fourcc `mdia` ) == name ( _vd_fourcc `minf` ) { ^ 0 } {}
    ? | | == name ( _vd_fourcc `stbl` ) == name ( _vd_fourcc `edts` ) | == name ( _vd_fourcc `mvex` ) == name ( _vd_fourcc `moof` ) { ^ 0 } {}
    ? == name ( _vd_fourcc `traf` ) { ^ 0 } {}
    ? == name ( _vd_fourcc `stsd` ) { ^ 8 } {}
    ? | == name ( _vd_fourcc `jpeg` ) | == name ( _vd_fourcc `mp4v` ) == name ( _vd_fourcc `avc1` ) { ^ 78 } {}
    ? == name ( _vd_fourcc `mp4a` ) { ^ 28 } {}
    ^ -1
}

// Every box's size and name, and the words of the boxes that hold none.
@ box_fields ( Slice u ) d ( Vec i ) at i from i end → v {
    : ~ i p from
    ~ & <= + p 8 end < ( vec_len [i] at ) 4000 {
        : i size ( _vd_be32 d p )
        : i name ( _vd_be32 d + p 4 )
        : i to ? | < size 8 > size - end p end + p size
        ( vec_push [i] at p )
        ( vec_push [i] at + p 4 )
        : i head ( box_head name )
        ? >= head 0 { ( box_fields d at + + p 8 head to ) } {
            : i words ? == name ( _vd_fourcc `mdat` ) 2 40
            : ~ i k 0
            ~ & < k words <= + + p 12 * k 4 to { ( vec_push [i] at + + p 8 * k 4 ) = k + k 1 }
        }
        = p to
    }
}

@ riff_fields ( Slice u ) d ( Vec i ) at → v {
    : i n ( slice_len [u] d )
    : ~ i p 0
    ~ & < + p 8 n < ( vec_len [i] at ) 4000 {
        : i id ( _vd_be32 d p )
        : i len ( _vd_le32 d + p 4 )
        ( vec_push [i] at p )
        ( vec_push [i] at + p 4 )
        ? | == id ( _vd_fourcc `LIST` ) == id ( _vd_fourcc `RIFF` ) { ( vec_push [i] at + p 8 ) = p + p 12 } {
            // every word of a header, the first few of a payload
            : i words ? | == id ( _vd_fourcc `strh` ) | == id ( _vd_fourcc `strf` ) == id ( _vd_fourcc `idx1` ) 16 4
            : ~ i k 0
            ~ & < k words < + + p 8 * k 4 n { ( vec_push [i] at + + p 8 * k 4 ) = k + k 1 }
            = p + + p 8 + len & len 1
        }
    }
}

// Where the video's NAL units are and how long, by turns; none when it is
// not H.264.
@ units ( Vec u ) file → ( Vec i ) {
    : ( Vec i ) at ( vec_new [i] )
    ?? ( vid_demux_open ( vid_source_bytes ( vec_clone [u] file ) ) ) {
        F _ → {}
        T from → {
            : ~ % VidDemuxer d from
            : i k ( vid_demux_video d )
            ? < k 0 { ^ at } {}
            : VidStream f ( vid_demux_info d k )
            ? == 0 ( nurl_str_eq ( string_data . f codec ) `h264` ) { ^ at } {}
            : i wide ? == ( vec_len [u] . f setup ) 0 0 4
            : ~ b more T
            ~ more {
                ?? ( vid_demux_next d k ) {
                    F _ → { = more F }
                    T got → { ?? got { F → { = more F } T p → { ( units_of ( slice_from_vec [u] file ) . p off . p size wide at ) } } }
                }
            }
        }
    }
    ^ at
}

@ units_of ( Slice u ) d i from i size i wide ( Vec i ) at → v {
    : i end + from size
    : ~ i p from
    ~ < + p 4 end {
        ? == wide 4 {
            : i n ( _vd_be32 d p )
            ? | < n 1 > n - - end p 4 { ^ } {}
            ( vec_push [i] at + p 4 )
            ( vec_push [i] at n )
            = p + + p 4 n
        } {
            ? & == 0 ( _vd_be16 d p ) == 1 ( slice_byte d + p 2 ) {
                : ~ i q + p 3
                ~ & < q end ! & == 0 ( _vd_be16 d q ) == 1 ( slice_byte d + q 2 ) { = q + q 1 }
                ( vec_push [i] at + p 3 )
                ( vec_push [i] at - ? < q end q end + p 3 )
                = p q
            } { = p + p 1 }
        }
    }
}

@ flip ( Vec u ) out Rng r i p → v {
    ? < p ( vec_len [u] out ) { ( vec_put [u] out p # u ^^ # i ( vec_at [u] out p ) << 1 ( rng_below r 8 ) ) } {}
}

// Break one NAL unit.
@ damage_unit Rng r ( Vec u ) out ( Vec i ) nals → v {
    : i k * 2 ( rng_below r / ( vec_len [i] nals ) 2 )
    : i at ( vec_at [i] nals k )
    : i n ( vec_at [i] nals + k 1 )
    ? > + at n ( vec_len [u] out ) { ^ } {}
    : i how ( rng_below r 10 )
    ? < how 4 {
        : ~ i j + 1 ( rng_below r 3 )
        ~ > j 0 { ( flip out r + + at 1 ( rng_below r ? < n 13 n 12 ) ) = j - j 1 }
        ^
    } {}
    ? < how 6 { ( flip out r + at ( rng_below r n ) ) ^ } {}
    // its kind and whether others refer to it
    ? == how 6 { ( vec_put [u] out at # u ( rng_below r 128 ) ) ^ } {}
    ? == how 7 {
        // the rest is lost
        : ~ i j ( rng_below r n )
        ~ < j n { ( vec_put [u] out + at j # u 0 ) = j + j 1 }
        ^
    } {}
    // another unit in its place
    : i other * 2 ( rng_below r / ( vec_len [i] nals ) 2 )
    : i len ( vec_at [i] nals + other 1 )
    ? > + ( vec_at [i] nals other ) len ( vec_len [u] out ) { ^ } {}
    ( slice_move [u] ( slice_from_vec [u] out ) ( vec_at [i] nals other ) at ? < len n len n )
}

// Numbers that have broken parsers before.
@ nasty Rng r → i {
    : i k ( rng_below r 14 )
    ? == k 0 { ^ 0 } {}
    ? == k 1 { ^ 1 } {}
    ? == k 2 { ^ 4294967295 } {}
    ? == k 3 { ^ 2147483647 } {}
    ? == k 4 { ^ 2147483648 } {}
    ? == k 5 { ^ 65535 } {}
    ? == k 6 { ^ 65536 } {}
    ? == k 7 { ^ 4294967288 } {}
    ? == k 8 { ^ << 1 ( rng_below r 32 ) } {}
    ? == k 9 { ^ ( rng_below r 256 ) } {}
    ? == k 10 { ^ ( rng_below r 65536 ) } {}
    ? == k 11 { ^ 1073741824 } {}
    ? == k 12 { ^ 16777216 } {}
    ^ & ( rng_next r ) 4294967295
}

@ put32 ( Slice u ) d i at i x b big → v {
    ? <= + at 4 ( slice_len [u] d ) {
        ( slice_put_u32_le d at ? big # i ( nurl_bswap32 # u64 & x 4294967295 ) & x 4294967295 )
    } {}
}

@ damage Rng r ( Vec u ) from ( Vec i ) at ( Vec i ) nals → ( Vec u ) {
    : ~ ( Vec u ) out ( vec_clone [u] from )
    : i times + 1 ( rng_below r 4 )
    : ~ i t 0
    ~ < t times {
        : i n ( vec_len [u] out )
        ? < n 16 { ^ out } {}
        ? & > ( vec_len [i] nals ) 0 > ( rng_below r 4 ) 0 {
            ( damage_unit r out nals )
            = t + t 1
            continue
        } {}
        : i kind ( rng_below r 10 )
        ? & < kind 6 > ( vec_len [i] at ) 0 {
            : i p ( vec_at [i] at ( rng_below r ( vec_len [i] at ) ) )
            : ( Slice u ) d ( slice_from_vec [u] out )
            : b big == 0 & ( rng_next r ) 1
            // a little off what it was, or something nasty
            ? & == 0 ( rng_below r 3 ) <= + p 4 n {
                : i was ? big ( _vd_be32 d p ) ( _vd_le32 d p )
                ( put32 d p + was - ( rng_below r 9 ) 4 big )
            } { ( put32 d p ( nasty r ) big ) }
        } {
            ? < kind 8 {
                : i flips + 1 ( rng_below r 12 )
                : ~ i k 0
                ~ < k flips {
                    : i p ( rng_below r n )
                    ( vec_put [u] out p # u ^^ # i ( vec_at [u] out p ) << 1 ( rng_below r 8 ) )
                    = k + k 1
                }
            } {
                : i a ( rng_below r n )
                : i len + 1 ( rng_below r ? < - n a 4096 - n a 4096 )
                ? == kind 8 {
                    // the end is missing
                    : b _c ( vec_truncate [u] out ? == 0 ( rng_below r 2 ) a - n ( rng_below r 64 ) )
                } {
                    // a stretch twice, or one over another
                    : i to ( rng_below r n )
                    : i m ? < - n to len - n to len
                    ( slice_move [u] ( slice_from_vec [u] out ) a to ? < - n a m - n a m )
                }
            }
        }
        = t + t 1
    }
    ^ out
}

// ── What a program does with a file ─────────────────────────────────

@ drink inout VidReader r i most → i {
    : ~ i n 0
    ~ < n most {
        ?? ( vid_next r ) {
            F _ → { ^ n }
            T got → { ?? got { F → { ^ n } T f → {
                        ? == n 0 { : Image im ( vid_frame_image f 100 ) } {}
                        = n + n 1
                    } } }
        }
    }
    ^ n
}

@ open_bytes ( Vec u ) bytes → !VidReader VideoErr { ^ ( vid_reader ( vid_source_bytes ( vec_clone [u] bytes ) ) ( vid_codecs ) 2 ) }

@ use ( Vec u ) bytes → i {
    : ~ i got 0
    ?? ( vid_demux_open ( vid_source_bytes ( vec_clone [u] bytes ) ) ) {
        F _ → {}
        T from → {
            : ~ % VidDemuxer d from
            : ~ i k 0
            ~ < k ( vid_demux_streams d ) {
                : ~ b more T
                ~ more { ?? ( vid_demux_next d k ) { F _ → { = more F } T p → { ?? p { F → { = more F } T _ → { = got + got 1 } } } } }
                = k + k 1
            }
        }
    }
    ?? ( open_bytes bytes ) {
        F _ → {}
        T from → {
            : ~ VidReader r from
            = got + got ( drink r 40 )
            : VidStream f ( vid_info r )
            ?? ( vid_seek r + . f start / . f duration 2 ) { T _ → { = got + got ( drink r 3 ) } F _ → {} }
            ?? ( vid_spread r 5 ) { T _ → { = got + got ( drink r 5 ) } F _ → {} }
            // every frame there is, or one a second, for as long as the file
            // says it is
            ?? ( vid_rate r ? > ( vec_len [u] bytes ) 20000 1 500 1 ) { T _ → { = got + got ( drink r 60 ) } F _ → {} }
            : ( Vec i ) times ( vec_new [i] )
            : ~ i k 0
            ~ < k 40 { ( vec_push [i] times + . f start / * k ? > . f duration 0 . f duration 100000 40 ) = k + k 1 }
            ( vid_at r times )
            = got + got ( drink r 40 )
        }
    }
    ^ got
}

@ keep s dir s why i round ( Vec u ) bytes → v {
    : String name ( string_from why )
    ( string_push_str name `-` )
    ( string_push_int name round )
    : String path ( path_join dir ( string_data name ) )
    ( save ( string_data path ) bytes )
    ( nurl_print `FAIL ` ) ( nurl_print ( string_data path ) ) ( nurl_print `\n` )
}

@ save s path ( Vec u ) bytes → v {
    ?? ( write_file_bytes path bytes ) {
        T _ → {}
        F _ → { ( nurl_print `cannot write ` ) ( nurl_print path ) ( nurl_print `\n` ) ( nurl_exit 2 ) }
    }
}

@ main → i {
    ? < ( nurl_argc ) 5 { ( nurl_print `fuzz <iterations> <seed> <keep-dir> <file> …\n` ) ^ 2 } {}
    : i rounds ( nurl_str_to_int ( nurl_argv 1 ) )
    : Rng r ( rng_seed ( nurl_str_to_int ( nurl_argv 2 ) ) )
    : s dir ( nurl_argv 3 )
    : ( Vec ( Vec u ) ) files ( vec_new [( Vec u )] )
    : ( Vec ( Vec i ) ) places ( vec_new [( Vec i )] )
    : ( Vec ( Vec i ) ) nals ( vec_new [( Vec i )] )
    : ~ i a 4
    ~ < a ( nurl_argc ) {
        ?? ( read_file_bytes ( nurl_argv a ) ) {
            F _ → { ( nurl_print `cannot read ` ) ( nurl_print ( nurl_argv a ) ) ( nurl_print `\n` ) ^ 2 }
            T b → {
                ( vec_push [( Vec i )] places ( fields ( slice_from_vec [u] b ) ) )
                ( vec_push [( Vec i )] nals ( units b ) )
                ( vec_push [( Vec u )] files b )
            }
        }
        = a + a 1
    }
    : String running ( path_join dir `running` )
    : ~ i bad 0
    : ~ i alive 0
    : ~ i slowest 0
    : ~ i k 0
    ~ & < k rounds < bad 10 {
        : i which ( rng_below r ( vec_len [( Vec u )] files ) )
        : ( Vec u ) bytes ( damage r ( vec_at [( Vec u )] files which ) ( vec_at [( Vec i )] places which ) ( vec_at [( Vec i )] nals which ) )
        // A sanitizer or a signal ends the program at once: what did it is
        // on disk before it is tried.
        ( save ( string_data running ) bytes )
        : i t0 ( monotonic_ns )
        : ~ i got 0
        : !v PanicInfo end ( recover \ → v { = got ( use bytes ) } )
        : i ms / - ( monotonic_ns ) t0 1000000
        ? > ms slowest { = slowest ms } {}
        ?? end {
            F p → {
                ( nurl_print `panic: ` ) ( nurl_print ( string_data . p msg ) ) ( nurl_print `\n` )
                ( keep dir `panic` k bytes )
                = bad + bad 1
            }
            T _ → {
                ? > got 0 { = alive + alive 1 } {}
                // generous: a sanitizer build on a busy machine
                ? > ms + 5000 / ( vec_len [u] bytes ) 20 { ( keep dir `slow` k bytes ) = bad + bad 1 } {}
            }
        }
        = k + k 1
    }
    ?? ( file_delete ( string_data running ) ) { T _ → {} F _ → {} }
    ( nurl_print ( nurl_str_int k ) ) ( nurl_print ` rounds, ` )
    ( nurl_print ( nurl_str_int alive ) ) ( nurl_print ` still gave packets or frames, slowest ` )
    ( nurl_print ( nurl_str_int slowest ) ) ( nurl_print ` ms, ` )
    ( nurl_print ( nurl_str_int bad ) ) ( nurl_print ` failed\n` )
    ^ ? > bad 0 1 0
}
