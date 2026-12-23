// packages/video/src/demux.nu — what a container hands out.
//
// A demuxer turns a file into streams, and a stream into packets: the
// compressed pictures or sound, each with its time. It knows nothing of
// what is inside them. A VidStream carries everything a decoder needs to
// start, a Packet everything it needs to go on, so a codec and a container
// never meet.
//
// Every stream has a cursor of its own. `vid_demux_next` moves it and answers
// the packet's place and times, not its bytes, so looking ahead over a
// hundred packets costs their headers; `vid_demux_read` fetches the bytes of
// one. Packets come in the order they are stored, which is decoding order.
// A cursor is a Place, a plain value a caller may keep and go back to:
// seeking (seek.nu) and looking ahead are built from that, once for every
// container.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `err.nu`
$ `timebase.nu`
$ `source.nu`

: | VidStreamKind { VidIsVideo VidIsAudio VidIsOther }

// The colour of a picture, by the code points of ITU-T H.273; 2 is
// "unspecified". `full`: luma uses 0 to 255, not 16 to 235.
: VidColour { i matrix i primaries i transfer b full }

@ vid_colour_unknown → VidColour { ^ @ VidColour { 2 2 2 F } }

: VidStream {
    VidStreamKind kind
    String codec  // `h264`, `mjpeg`, `aac` …; empty when it has no name here
    String tag  // what the container calls it
    ( Vec u ) setup  // the decoder's setup bytes, as the container stores them
    VidTimebase tb
    i start  // the first timestamp shown
    i duration  // in ticks, 0 when the container does not say
    i packets  // how many, 0 when the container does not say
    // video
    i width  // as coded, before rotation
    i height
    i rotation  // clockwise quarter turns that bring it upright, 0 to 3
    b mirror  // flipped left to right, after the rotation
    i sar_num  // the shape of a pixel, 1:1 when not said
    i sar_den
    VidColour colour
    b counted  // the container knows no times: a packet's is its number, and
    // a picture stored before one shown earlier has a number too low
    b cover  // a still that belongs to the file, not a moving picture
    // audio
    i rate
    i channels
    i bits
}

@ vid_stream_new VidStreamKind kind VidTimebase tb → VidStream {
    ^ @ VidStream {
        kind ( string_new ) ( string_new ) ( vec_new [u] ) tb 0 0 0
        0 0 0 F 1 1 ( vid_colour_unknown ) F F
        0 0 0
    }
}

: VidPacket {
    i stream
    i off  // where its bytes start in the source
    i size
    i pts  // when it is shown, VID_TS_NONE when the container does not say
    i dts  // when it is decoded
    i dur
    b key  // decoding can start here
    b hidden  // decoded for others' sake, outside what an edit list shows
    b cut  // not what follows the packet before it: the decoder starts anew
    i setup  // which of the stream's setups it was coded with (vid_demux_setup)
}

// A cursor, in numbers whose meaning is the container's own.
: VidPlace { i a i b i c i d i e i f i g i h i j i k i l i m }

@ vid_place_zero → VidPlace { ^ @ VidPlace { 0 0 0 0 0 0 0 0 0 0 0 0 } }

% VidDemuxer [T] : Send {
    @ vid_demux_name T self → s
    @ vid_demux_streams T self → i
    @ vid_demux_info T self i k → VidStream
    // Stream k as its packets of setup `n` have it. Nearly every file has one
    // setup, 0, which is what vid_demux_info tells.
    @ vid_demux_setup T self i k i n → VidStream
    // The next packet of stream k; F after its last. After an error that
    // is about damage the next call goes on behind the damage, or answers F.
    @ vid_demux_next inout T self i k → !?VidPacket VideoErr
    // Where stream k's cursor stands, and back to there. A Place is only
    // good for the stream and the demuxer it came from.
    @ vid_demux_tell T self i k → VidPlace
    @ vid_demux_go inout T self i k VidPlace at → v
    // A place before a key packet of stream k that is shown at or before
    // `pts`, a late one, by the index the file itself has; F when it has
    // none worth asking. What a file says need not be so: whoever goes there
    // looks at the packet.
    @ vid_demux_index inout T self i k i pts → ?VidPlace
    @ vid_demux_read inout T self VidPacket p → !( Vec u ) VideoErr
}

@ vid_no_packet → !?VidPacket VideoErr { ^ @ !?VidPacket VideoErr { T @ ?VidPacket { F } } }

@ vid_some_packet VidPacket p → !?VidPacket VideoErr { ^ @ !?VidPacket VideoErr { T @ ?VidPacket { T p } } }

// The first moving picture among the streams, else the first picture, else
// -1.
@ vid_demux_video %VidDemuxer d → i {
    : ~ i still -1
    : ~ i k 0
    ~ < k ( vid_demux_streams d ) {
        : VidStream f ( vid_demux_info d k )
        ?? . f kind {
            VidIsVideo → {
                ? ! . f cover { ^ k } {}
                ? < still 0 { = still k } {}
            }
            _ → {}
        }
        = k + k 1
    }
    ^ still
}
