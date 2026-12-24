// packages/video/src/probe.nu — which container a file is.
//
// Decided by its first bytes, never by its name.

$ `stdlib/core/vec.nu`
$ `err.nu`
$ `source.nu`
$ `demux.nu`
$ `avi.nu`

@ vid_demux_open sink %VidSource src → !

% VidDemuxer VideoErr {
    : ( Vec u ) head_v ( vec_zeroed [u] 16 )
    : ( Slice u ) head ( slice_from_vec [u] head_v )
    : i _n \ ( vid_source_read src head 0 )
    ? & == ( _vd_be32 head 0 ) ( _vd_fourcc `RIFF` ) == ( _vd_be32 head 8 ) ( _vd_fourcc `AVI ` ) {
        : VidAviFile a \ ( vid_avi_parse src )
        ^ @ !% VidDemuxer VideoErr { T ( dyn VidDemuxer a ) }
    } {}
    ^ @ !% VidDemuxer VideoErr { F ( vid_err_unsupported ( string_data ( __pr_name head ) ) ) }
}

// What the bytes look like, when it is something known.
@ __pr_name ( Slice u ) h → String {
    ? == ( _vd_be32 h 4 ) ( _vd_fourcc `ftyp` ) { ^ ( string_from `MP4/MOV files are not read here` ) } {}
    ? == ( _vd_be32 h 0 ) 440786851 { ^ ( string_from `Matroska/WebM files are not read here` ) } {}
    ? == ( _vd_be24 h 0 ) 4607062 { ^ ( string_from `FLV files are not read here` ) } {}
    ? & == ( slice_byte h 0 ) 71 == 0 0 { ^ ( string_from `MPEG transport streams are not read here` ) } {}
    ^ ( string_from `the file is no video container known here` )
}
