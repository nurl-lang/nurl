// packages/video/src/decode.nu — what a decoder does.
//
// Packets in, frames out, and nothing about where the packets came from.
// Another codec, or a hardware decoder, is another implementation of the
// one trait; the reader and its callers do not change.
//
// A program lists the codecs it wants (`vid_codecs_new`, then `vid_codecs_add` with
// each module's own `…_codec`). A codec that is not listed is not linked.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `err.nu`
$ `demux.nu`
$ `frame.nu`

% VidDecoder [T] : Send {
    // The packets that follow were coded with another setup, that of `f`.
    @ vid_decode_setup inout T self VidStream f → !v VideoErr
    // Take one packet's bytes, in decoding order. An error says what was
    // wrong with it; the decoder goes on with the next.
    @ vid_decode_feed inout T self VidPacket p sink ( Vec u ) data → !v VideoErr
    // What the packet fed last was: 0 one or more whole frames, 1 the first
    // half of one, whose second half the next packet has, 2 that second half.
    // (Some files keep the two fields of an interlaced frame apart.)
    @ vid_decode_part T self → i
    // The next finished frame, in the order they are shown; F when it wants
    // more packets first. An error stands for a picture nothing came of; the
    // next call goes on behind it.
    @ vid_decode_next inout T self → !?VidFrame VideoErr
    // Hand out all that is decoded without waiting for what could still be
    // shown before it. More packets may follow.
    @ vid_decode_drain inout T self → v
    // Forget everything: the next packet is a key packet somewhere else.
    // `keep`: but for the frames that were drained and not taken yet.
    @ vid_decode_reset inout T self b keep → v
    // Whether decoding can begin with this one, which the file says is a key
    // packet: 1 yes, 0 no, 2 when that takes a look at the next packet too
    // (it may have the second half of a frame). `next` is empty at first.
    @ vid_decode_begins T self ( Slice u ) data ( Slice u ) next → i
    // Whether no other packet needs this one, so that it can be left out
    // when its own frame is not wanted.
    @ vid_decode_spare T self ( Slice u ) data → b
}

// A way to start decoders: the codec's name as VidStream has it, and a
// decoder for one stream. `threads` is how many it may use, 1 or more.
% VidCodec [T] : Send {
    @ vid_codec_name T self → s
    @ vid_codec_open T self VidStream f i threads → !% VidDecoder VideoErr
}

: VidCodecs { ( Vec % VidCodec ) list }

@ vid_codecs_new → VidCodecs { ^ @ VidCodecs { ( vec_new [% VidCodec] ) } }

@ vid_codecs_add inout VidCodecs c sink %VidCodec one → v { ( vec_push [% VidCodec] . c list one ) }

// A decoder for the stream, or what it would take.
@ vid_codecs_open VidCodecs c VidStream f i threads → !

% VidDecoder VideoErr {
    ~ one . c list {
        ? != 0 ( nurl_str_eq ( vid_codec_name one ) ( string_data . f codec ) ) { ^ ( vid_codec_open one f threads ) } {}
    }
    : String m ( string_from `no decoder for ` )
    ( string_push_str m ? == 0 ( string_len . f codec ) `video of an unknown kind` ( string_data . f codec ) )
    ( string_push_str m ` (` )
    ( string_push_str m ( string_data . f tag ) )
    ( string_push_str m `)` )
    ^ @ !% VidDecoder VideoErr { F @ VideoErr { VideoUnsupported m } }
}
