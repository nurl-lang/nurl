// diag_mmio_write64_in_checked_code.nu — a 64-bit write to any address is raw
// memory, as mmio_write32 is (AGORA-2096).
$ `stdlib/hal/mmio.nu`

@ main → i {
    ( mmio_write64 8 1 )
    ^ 0
}
