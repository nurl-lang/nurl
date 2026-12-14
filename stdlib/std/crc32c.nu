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
// The table walk is slicing-by-8 over one 8 KiB table built once per
// process (the same scheme `std/deflate.nu` uses for CRC-32), so a 4 KiB
// metadata block costs 512 table rounds rather than 4096.
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

: ~ i g_crc32c_tab 0

@ __crc32c_tab_build → ( Vec u32 ) {
    : ( Vec u32 ) t ( vec_with_cap [u32] 2048 )
    : b _l ( vec_set_len [u32] t 2048 )
    : *u32 tp ( vec_data [u32] t )
    : ~ i b 0
    ~ < b 256 {
        : ~ i c b
        : ~ i k 0
        ~ < k 8 {
            : i mask - 0 & c 1
            = c ^^ >> c 1 & 2197175160 mask  // 0x82F63B78
            = k + k 1
        }
        = . tp b # u32 c
        = b + b 1
    }
    ~ < b 2048 {
        : i prev # i . tp - b 256
        = . tp b # u32 ^^ >> prev 8 # i . tp & prev 255
        = b + b 1
    }
    ^ t
}

@ __crc32c_tab → ( Vec u32 ) {
    ? == g_crc32c_tab 0 {
        // Publish-once slot 6; the registry of slots is in
        // stdlib/std/tls_server.nu. The winner lives as long as the
        // program, through the global.
        = g_crc32c_tab ( vec_publish_once [u32] 6 ( __crc32c_tab_build ) )
    } {}
    ^ @ ( Vec u32 ) { # s g_crc32c_tab }
}

@ __crc32c_run i crc0 ( Slice u ) data → i {
    : *u d ( slice_data [u] data )
    : i n ( slice_len [u] data )
    : ( Vec u32 ) tab ( __crc32c_tab )
    : *u32 t ( vec_data [u32] tab )
    : ~ i crc & crc0 4294967295
    : ~ i i 0
    ~ <= + i 8 n {
        : i lo ^^ crc | | | # i . d i << # i . d + i 1 8 << # i . d + i 2 16 << # i . d + i 3 24
        : i hi | | | # i . d + i 4 << # i . d + i 5 8 << # i . d + i 6 16 << # i . d + i 7 24
        : i x0 ^^ # i . t + 1792 & lo 255 # i . t + 1536 & >> lo 8 255
        : i x1 ^^ # i . t + 1280 & >> lo 16 255 # i . t + 1024 >> lo 24
        : i x2 ^^ # i . t + 768 & hi 255 # i . t + 512 & >> hi 8 255
        : i x3 ^^ # i . t + 256 & >> hi 16 255 # i . t >> hi 24
        = crc ^^ ^^ x0 x1 ^^ x2 x3
        = i + i 8
    }
    ~ < i n {
        = crc ^^ # i . t & 255 ^^ crc # i . d i >> crc 8
        = i + i 1
    }
    ^ crc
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
    : ( Vec u32 ) tab ( __crc32c_tab )
    : *u32 t ( vec_data [u32] tab )
    : ~ i crc & crc0 4294967295
    : ~ i k 0
    ~ < k 4 {
        = crc ^^ # i . t & 255 ^^ crc & >> x * k 8 255 >> crc 8
        = k + k 1
    }
    ^ crc
}
