// packages/video/src/probe.nu — which container a file is.
//
// Decided by its first bytes, never by its name.

$ `stdlib/core/vec.nu`
$ `err.nu`
$ `source.nu`
$ `demux.nu`
$ `avi.nu`
$ `mp4.nu`
$ `mkv.nu`

@ vid_demux_open sink %VidSource src → !

% VidDemuxer VideoErr {
    : ( Vec u ) head_v ( vec_zeroed [u] 16 )
    : ( Slice u ) head ( slice_from_vec [u] head_v )
    : i _n \ ( vid_source_read src head 0 )
    ? ( vid_is_avi head ) {
        : VidAviFile a \ ( vid_avi_parse src )
        ^ @ !% VidDemuxer VideoErr { T ( dyn VidDemuxer a ) }
    } {}
    ? ( vid_is_mp4 head ) {
        : VidMp4File m \ ( vid_mp4_parse src )
        ^ @ !% VidDemuxer VideoErr { T ( dyn VidDemuxer m ) }
    } {}
    ? ( vid_is_mkv head ) {
        : VidMkvFile k \ ( vid_mkv_parse src )
        ^ @ !% VidDemuxer VideoErr { T ( dyn VidDemuxer k ) }
    } {}
    ^ @ !% VidDemuxer VideoErr { F ( vid_err_unsupported ( string_data ( __pr_name head ) ) ) }
}

// What the bytes look like, when it is something known.
@ __pr_name ( Slice u ) h → String {
    ? == ( _vd_be24 h 0 ) 4607062 { ^ ( string_from `FLV files are not read here` ) } {}
    ? & == ( slice_byte h 0 ) 71 == 0 0 { ^ ( string_from `MPEG transport streams are not read here` ) } {}
    ^ ( string_from `the file is no video container known here` )
}
