// packages/video/src/mp4_samples.nu — the sample tables of a track.
//
// A track says where its samples are in six tables: how long each lasts
// (stts, runs of equal ones), how much later than decoded each is shown
// (ctts, runs), how many each chunk holds (stsc, runs of equal chunks),
// where each chunk starts (stco or co64), how large each sample is (stsz)
// and which are keys (stss). The tables stay in the file. A cursor holds
// its place in every one of them, so the next sample costs a few numbers
// out of a page per table.

$ `stdlib/core/vec.nu`
$ `err.nu`
$ `timebase.nu`
$ `source.nu`
$ `mp4_box.nu`

// No time in a file is taken seriously past this, so that sums of a few
// never overflow.
: i MP4_FAR 1152921504606846976

// Where the one edit of a track without an edit list begins.
: i MP4_WHOLE -1152921504606846976

: Mp4Tables {
    Mp4Table stts
    Mp4Table ctts
    Mp4Table stsc
    Mp4Table stco  // 4 or 8 bytes an entry
    Mp4Table stsz  // no entries when all samples are `same` bytes
    i size_bits  // of an stsz entry: 32, or 4, 8 or 16 of an stz2
    Mp4Table stss
    b all_key  // there is no stss: every sample is a key
    i same
    i count  // samples in all
    i group  // sound in plain samples: how many go in one packet, else 1
    i early  // the most any sample is shown before its decoding time
    i setups  // sample descriptions there are
    b in_order  // the runs of stsc are, each beginning behind the one before
}

@ _mp4_no_tables → Mp4Tables {
    : Mp4Table n ( _mp4_no_table )
    ^ @ Mp4Tables { n n n n n 32 n T 0 0 1 0 1 F }
}

// One page a table, so that following all of them at once never reads the
// same page twice.
: Mp4Pages {
    VidPager stts
    VidPager ctts
    VidPager stsc
    VidPager stco
    VidPager stsz
    VidPager stss
}

@ _mp4_pages → Mp4Pages {
    ^ @ Mp4Pages { ( vid_pager_new ) ( vid_pager_new ) ( vid_pager_new ) ( vid_pager_new ) ( vid_pager_new ) ( vid_pager_new ) }
}

@ _mp4_pages_failed Mp4Pages g → b {
    ^ | | | . . g stsz failed . . g stco failed . . g stts failed | . . g stsc failed | . . g ctts failed . . g stss failed
}

// Before sample `n`. The `…_left` are what is left of the run the table's
// index is at; `chunk` is the one `off` lies in.
: Mp4At {
    i n
    i dts
    i stts_i i stts_left
    i ctts_i i ctts_left
    i stsc_i
    i chunk i chunk_left
    i off
    i key_i
}

@ _mp4_first → Mp4At { ^ @ Mp4At { 0 0 -1 0 -1 0 -1 -1 0 0 0 } }

// A sample, or a packet of plain sound samples. `dts` is moved so that
// neither it nor any later sample is shown before it; VID_TS_NONE where no
// such time is known.
: Mp4Sample { i off i size i dts i cts i dur b key i setup }

@ _mp4_size inout Mp4Pages g %VidSource src Mp4Tables t i n → i {
    ? != . t same 0 { ^ . t same } {}
    ? >= n . t count { ^ 0 } {}
    : i at . . t stsz off
    ? == . t size_bits 32 { ^ ( vid_pager_u32be . g stsz src + at * n 4 ) } {}
    ? == . t size_bits 16 { ^ ( vid_pager_u16be . g stsz src + at * n 2 ) } {}
    ? == . t size_bits 8 { ^ ( vid_pager_u8 . g stsz src + at n ) } {}
    : i two ( vid_pager_u8 . g stsz src + at / n 2 )
    ^ ? == & n 1 0 >> two 4 & two 15
}

// Into the next chunk that holds samples; F when there is none.
@ __ms_chunk inout Mp4Pages g %VidSource src Mp4Tables t inout Mp4At c → b {
    ~ == . c chunk_left 0 {
        = . c chunk + . c chunk 1
        ? >= . c chunk . . t stco count { ^ F } {}
        // Runs name their first chunk, counted from 1.
        ~ & < + . c stsc_i 1 . . t stsc count <= ( _mp4_entry . g stsc src . t stsc + . c stsc_i 1 0 ) + . c chunk 1 {
            = . c stsc_i + . c stsc_i 1
        }
        = . c chunk_left ? < . c stsc_i 0 0 ( _mp4_entry . g stsc src . t stsc . c stsc_i 4 )
        : i e + . . t stco off * . c chunk . . t stco width
        = . c off ? == . . t stco width 8 ( vid_pager_u64be . g stco src e ) ( vid_pager_u32be . g stco src e )
    }
    ^ T
}

// How long the sample at the cursor lasts. Past the table's end the last
// entry goes on.
@ __ms_delta inout Mp4Pages g %VidSource src Mp4Tables t inout Mp4At c → i {
    ~ & == . c stts_left 0 < + . c stts_i 1 . . t stts count {
        = . c stts_i + . c stts_i 1
        = . c stts_left ( _mp4_entry . g stts src . t stts . c stts_i 0 )
    }
    ? > . c stts_left 0 { = . c stts_left - . c stts_left 1 } {}
    ^ ? < . c stts_i 0 0 ( _mp4_entry . g stts src . t stts . c stts_i 4 )
}

// How much later than decoded it is shown; signed, whatever the table's
// version says, as everyone writes it.
@ __ms_later inout Mp4Pages g %VidSource src Mp4Tables t inout Mp4At c → i {
    ~ & == . c ctts_left 0 < + . c ctts_i 1 . . t ctts count {
        = . c ctts_i + . c ctts_i 1
        = . c ctts_left ( _mp4_entry . g ctts src . t ctts . c ctts_i 0 )
    }
    ? == . c ctts_left 0 { ^ 0 } {}
    = . c ctts_left - . c ctts_left 1
    ^ ( _vd_sign32 ( _mp4_entry . g ctts src . t ctts . c ctts_i 4 ) )
}

@ __ms_key inout Mp4Pages g %VidSource src Mp4Tables t inout Mp4At c → b {
    ? . t all_key { ^ T } {}
    // samples are counted from 1 there, ascending
    : i no + . c n 1
    ~ & < . c key_i . . t stss count < ( _mp4_entry . g stss src . t stss . c key_i 0 ) no { = . c key_i + . c key_i 1 }
    ^ & < . c key_i . . t stss count == ( _mp4_entry . g stss src . t stss . c key_i 0 ) no
}

// Which of `n` sample descriptions the number `k`, counted from 1, names.
@ _mp4_setup i k i n → i { ^ ? & > k 1 <= k n - k 1 0 }

// The sample at the cursor, which moves past it. F after the last.
@ _mp4_sample inout Mp4Pages g %VidSource src Mp4Tables t inout Mp4At c → !?Mp4Sample VideoErr {
    ? | >= . c n . t count ! ( __ms_chunk g src t c ) { ^ @ !?Mp4Sample VideoErr { T @ ?Mp4Sample { F } } } {}
    : i dts . c dts
    : i off . c off
    : b key ( __ms_key g src t c )
    : i later ( __ms_later g src t c )
    : ~ i size ( _mp4_size g src t . c n )
    : ~ i dur ( __ms_delta g src t c )
    : i setup ? | < . t setups 2 < . c stsc_i 0 0 ( _mp4_setup ( _mp4_entry . g stsc src . t stsc . c stsc_i 8 ) . t setups )
    : ~ i many 1
    ? > . t group 1 {
        // plain sound: every sample one tick, all of one size
        = many ? < . c chunk_left . t group . c chunk_left . t group
        ? > many - . t count . c n { = many - . t count . c n } {}
        = dur * dur many
        = size * size many
    } {}
    = . c chunk_left - . c chunk_left many
    = . c n + . c n many
    = . c dts + dts dur
    = . c off + off size
    // `off` first: the sum may have wrapped
    : i end ( vid_source_size src )
    ? | > . c dts MP4_FAR | | < off 0 > off end > . c off end {
        ^ @ !?Mp4Sample VideoErr { F ( vid_err_damaged `a sample table points outside the file` ) }
    } {}
    ? ( _mp4_pages_failed g ) {
        ^ @ !?Mp4Sample VideoErr { F @ VideoErr { VideoIo ( string_from `cannot read the video` ) } }
    } {}
    ^ @ !?Mp4Sample VideoErr { T @ ?Mp4Sample { T @ Mp4Sample { off size - dts . t early + dts later dur key setup } } }
}
