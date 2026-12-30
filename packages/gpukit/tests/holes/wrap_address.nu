$ `stdlib/core/io.nu`
$ `src/dev.nu`
// A buffer over any address: gk_buf_wrap is raw.
// REFUSED: 'gk_buf_wrap' is declared 'raw'
@ main → i { ^ ( gk_buf_len ( gk_buf_wrap 4096 1048576 GK_F64 ) ) }
