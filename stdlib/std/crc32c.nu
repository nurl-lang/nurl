// stdlib/std/crc32c.nu — CRC-32C (Castagnoli, reflected polynomial
// 0x82F63B78), the checksum ext4's metadata, jbd2's journal blocks and
// iSCSI use.
//
// TWO SPELLINGS, because two conventions exist and mixing them up is a
// bug that only shows on a volume someone else wrote:
//
//   crc32c        the textbook CRC: start at all-ones, invert at the end.
//                 crc32c("123456789") = 0xE3069283.
//   crc32c_raw    Linux's `crc32c(crc, p, len)`: no inversion on either
//                 side, so a running value is threaded through several
//                 calls and the caller decides where the chain starts.
//                 ext4 starts at ~0 and stores the result as is.
//
// Both run over std/crc.nu.
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/crc.nu`

@ __crc32c_poly → CrcPoly {
    ^ @ CrcPoly {
        0x06992cea2 0x00d3b6092 0x0740eef02 0x09e4addf8 0x0f20c0dfe 0x14cd00bd6
        0x0dd45aab8 0x0dea713f1 0x105ec76f1
    }
}

@ __crc32c_tab → ( Vec u32 ) {
    // Publish-once slot 6; the registry of slots is in
    // stdlib/std/tls_server.nu. The winner lives as long as the program.
    : ~ i w ( once_published 6 )
    ? == w 0 { = w ( vec_publish_once [u32] 6 ( crc_table 2197175160 ) ) } {}
    ^ # ( Vec u32 ) w
}

@ __crc32c_run i crc0 ( Slice u ) data → i {
    : ( Vec u32 ) tab ( __crc32c_tab )
    ^ ( crc_run data & crc0 4294967295 ( __crc32c_poly ) ( slice_from_vec [u32] tab ) )
}

// Linux's crc32c(crc, p, len): no inversion in or out.
@ crc32c_raw i crc ( Slice u ) data → i { ^ ( __crc32c_run crc data ) }

// The standard CRC-32C of `data`.
@ crc32c ( Slice u ) data → i {
    ^ & ^^ ( __crc32c_run 4294967295 data ) 4294967295 4294967295
}

// crc32c_raw over the four little-endian bytes of `x` — a field's value
// folded into a running checksum without a buffer to hold it.
@ crc32c_raw_u32 i crc0 i x → i {
    : ( Vec u32 ) t ( __crc32c_tab )
    : ~ i crc & crc0 4294967295
    : ~ i k 0
    ~ < k 4 {
        = crc ^^ # i ( vec_at [u32] t & 255 ^^ crc & >> x * k 8 255 ) >> crc 8
        = k + k 1
    }
    ^ crc
}
