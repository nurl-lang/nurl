// packages/video/src/out_file.nu — a file that has its name only once it is whole.
//
// Until then it grows in a directory of its own beside its place,
// `video.part.` and six letters that nothing had for a name: a run that
// breaks off leaves an older file as it was, two runs do not meet, and no
// link leads a byte anywhere else.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `err.nu`

: VidOutFile {
    File out
    String path
    String dir  // where it is until it is finished
    String part  // and what it is called there
    i at  // bytes written
    b open  // until it has its name
    b broken  // something could not be written: what is there fits no more
}

// Whether `path` ends in `ext`, in letters of either size.
@ _vd_ends s path s ext → b {
    : i n ( nurl_str_len path )
    : i m ( nurl_str_len ext )
    ? <= n m { ^ F } {}
    : String low ( string_to_lower ( string_from ( nurl_str_slice path - n m m ) ) )
    ^ != 0 ( nurl_str_eq ( string_data low ) ext )
}

@ _vd_file s path → !VidOutFile VideoErr {
    // (found out now, not after the last picture)
    ? == 2 ( nurl_path_type path ) { ^ @ !VidOutFile VideoErr { F @ VideoErr { VideoIo ( string_from `cannot write the video: a directory has its name` ) } } } {}
    : String name ( path_basename path )
    : !String IoErr made ( fs_tempdir ( string_data ( path_dirname path ) ) `video.part.` )
    : String dir ?? made { T d → d F e → { ^ @ !VidOutFile VideoErr { F ( vid_err_io `cannot write the video` e ) } } }
    : String part ( path_join ( string_data dir ) ( string_data name ) )
    : !File IoErr opened ( file_create ( string_data part ) )
    : File out ?? opened {
        T f → f
        F e → {
            ?? ( dir_remove ( string_data dir ) ) { T _ → {} F _ → {} }
            ^ @ !VidOutFile VideoErr { F ( vid_err_io `cannot write the video` e ) }
        }
    }
    ^ @ !VidOutFile VideoErr { T @ VidOutFile { out ( string_from path ) dir part 0 T F } }
}

@ _vd_file_failed inout VidOutFile p IoErr e → !v VideoErr {
    = . p broken T
    ^ @ !v VideoErr { F ( vid_err_io `cannot write the video` e ) }
}

// Whether more can be written.
@ _vd_file_ready VidOutFile p → !v VideoErr {
    ? ! . p open { ^ @ !v VideoErr { F ( vid_err_unsupported `this video is finished` ) } } {}
    ? . p broken { ^ @ !v VideoErr { F @ VideoErr { VideoIo ( string_from `cannot write the video: a part of it is missing` ) } } } {}
    ^ @ !v VideoErr { T 0 }
}

@ _vd_file_put inout VidOutFile p ( Vec u ) data → !v VideoErr {
    ?? ( file_write_chunk . p out data ) {
        T _ → { = . p at + . p at ( vec_len [u] data ) ^ @ !v VideoErr { T 0 } }
        F e → { ^ ( _vd_file_failed p e ) }
    }
}

// `data` at byte `off` of what is already written.
@ _vd_file_patch inout VidOutFile p i off ( Vec u ) data → !v VideoErr {
    ?? ( file_seek . p out off FS_SEEK_SET ) {
        T _ → {}
        F e → { ^ ( _vd_file_failed p e ) }
    }
    ?? ( file_write_chunk . p out data ) {
        T _ → { ^ @ !v VideoErr { T 0 } }
        F e → { ^ ( _vd_file_failed p e ) }
    }
}

// All is written: close it.
@ _vd_file_close inout VidOutFile p → !v VideoErr {
    // (what was written may only now reach a full disk)
    ?? ( file_flush . p out ) { T _ → {} F e → { ^ ( _vd_file_failed p e ) } }
    ?? ( file_close . p out ) { T _ → {} F e → { ^ ( _vd_file_failed p e ) } }
    ^ @ !v VideoErr { T 0 }
}

// Give it its name; it is closed.
@ _vd_file_take inout VidOutFile p → !v VideoErr {
    ?? ( fs_rename ( string_data . p part ) ( string_data . p path ) ) {
        F e → { ^ ( _vd_file_failed p e ) }
        T _ → {
            = . p open F
            ?? ( dir_remove ( string_data . p dir ) ) { T _ → {} F _ → {} }
            ^ @ !v VideoErr { T 0 }
        }
    }
}

// One that has not got its name leaves nothing behind.
% Drop VidOutFile {
    @ drop sink VidOutFile p → v {
        ? . p open {
            ?? ( file_close . p out ) { T _ → {} F _ → {} }
            ?? ( file_delete ( string_data . p part ) ) { T _ → {} F _ → {} }
            ?? ( dir_remove ( string_data . p dir ) ) { T _ → {} F _ → {} }
        } {}
    }
}
