// packages/video/src/timebase.nu — exact time.
//
// A timestamp is a whole number of ticks of its stream's timebase, a
// fraction of a second. Nothing is rounded until a caller asks for another
// timebase, and that conversion is one function with a 128-bit product.

$ `stdlib/core/builtins.nu`

// One tick lasts num / den seconds; both are 1 to 2^31 - 1.
: VidTimebase { i num i den }

// The timestamp a packet has when its container gives it none.
: i VID_TS_NONE -9223372036854775808

: i __TB_MAX 2147483647

@ __tb_gcd i a i b → i {
    : ~ i x a
    : ~ i y b
    ~ != y 0 { : i r % x y = x y = y r }
    ^ x
}

// num / den in lowest terms, or 1/1 where a header names no usable fraction.
// Terms past 2^31 are halved together until they fit.
@ vid_timebase i num i den → VidTimebase {
    ? | < num 1 < den 1 { ^ @ VidTimebase { 1 1 } } {}
    : i g ( __tb_gcd num den )
    : ~ i n / num g
    : ~ i d / den g
    ~ | > n __TB_MAX > d __TB_MAX { = n >> n 1 = d >> d 1 }
    ^ @ VidTimebase { ? < n 1 1 n ? < d 1 1 d }
}

@ __tb_abs i x → u64 { ^ # u64 ? < x 0 - 0 x x }

// ts · n / d to the nearest whole number, halves away from zero; n and d
// are positive and below 2^62. A result past 63 bits is held at the end of
// the range.
@ vid_ts_scale i ts i n i d → i {
    ? == ts VID_TS_NONE { ^ VID_TS_NONE } {}
    : u64 a ( __tb_abs ts )
    : u64 b # u64 n
    : u64 c # u64 d
    : u64 lo * a b
    : ~ u64 hi # u64 ( nurl_umulhi a b )
    : u64 half >> c 1
    : ~ u64 low + lo half
    ? < low lo { = hi + hi 1 } {}
    ? >= hi c { ^ ? < ts 0 -9223372036854775807 9223372036854775807 } {}
    : ~ u64 q 0
    ? == hi 0 { = q / low c } {
        // Long division, one bit a step: hi < c < 2^62, so the remainder
        // shifted left never passes 64 bits.
        : ~ u64 rem hi
        : ~ i k 0
        ~ < k 64 {
            = rem | << rem 1 >> low 63
            = low << low 1
            = q << q 1
            ? >= rem c { = rem - rem c = q | q 1 } {}
            = k + k 1
        }
    }
    ? > q # u64 9223372036854775807 { ^ ? < ts 0 -9223372036854775807 9223372036854775807 } {}
    ^ ? < ts 0 - 0 # i q # i q
}

// A timestamp of timebase `from` in ticks of `to`.
@ vid_ts_rescale i ts VidTimebase from VidTimebase to → i { ^ ( vid_ts_scale ts * . from num . to den * . from den . to num ) }

// …in nanoseconds, and back, for callers that think in clock time. The way
// back lands on the same tick while a tick is longer than two nanoseconds.
@ vid_ts_to_ns i ts VidTimebase tb → i { ^ ( vid_ts_scale ts * . tb num 1000000000 . tb den ) }

@ vid_ts_from_ns i ns VidTimebase tb → i { ^ ( vid_ts_scale ns . tb den * . tb num 1000000000 ) }
