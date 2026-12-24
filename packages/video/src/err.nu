// packages/video/src/err.nu — why something could not be read.
//
//   VideoIo           the file could not be opened or read
//   VideoDamaged      the bytes are not what their format says
//   VideoUnsupported  well formed, and nothing here reads it; the text names it
//   VideoLimit        larger than this package agrees to handle
//
// Each carries a sentence for the person who opened the file.

$ `stdlib/core/string.nu`
$ `stdlib/core/errors.nu`

: | VideoErr {
    VideoIo String
    VideoDamaged String
    VideoUnsupported String
    VideoLimit String
}

// The sentence, a copy of the caller's own.
@ vid_err_text VideoErr e → String {
    ^ ?? e {
        VideoIo m → ( string_from ( string_data m ) )
        VideoDamaged m → ( string_from ( string_data m ) )
        VideoUnsupported m → ( string_from ( string_data m ) )
        VideoLimit m → ( string_from ( string_data m ) )
    }
}

@ vid_err_io s what IoErr e → VideoErr {
    : String m ( string_from what )
    ( string_push_str m `: ` )
    ( string_push_str m ( io_err_msg e ) )
    ^ @ VideoErr { VideoIo m }
}

@ vid_err_damaged s m → VideoErr { ^ @ VideoErr { VideoDamaged ( string_from m ) } }

@ vid_err_unsupported s m → VideoErr { ^ @ VideoErr { VideoUnsupported ( string_from m ) } }

@ vid_err_limit s m → VideoErr { ^ @ VideoErr { VideoLimit ( string_from m ) } }
