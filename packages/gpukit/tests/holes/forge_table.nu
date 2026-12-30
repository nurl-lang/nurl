$ `stdlib/core/io.nu`
$ `src/dev.nu`
// A byte buffer over any address.
@ main → i {
    : GkBBuf q @ GkBBuf { 4096 1048576 F @ ?GkMem { F } }
    ^ ( gk_bbuf_len q )
}
