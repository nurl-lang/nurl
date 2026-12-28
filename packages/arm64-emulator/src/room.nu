// src/room.nu — where mappings go: the stretches of the window between the
// heap and the stack that have been given back.
//
// `room` holds them as addresses and lengths, in turn, in order, whole pages,
// none touching the next. Below them all, down to the heap, everything from
// Machine.mmap_cur is untouched.

$ `stdlib/core/vec.nu`
$ `machine.nu`

// [from, to) is free from now on, whatever part of it was so already
@ room_add inout Machine m i from i to → v {
    : ( Vec i ) out ( vec_new [i] )
    : ~ i lo from
    : ~ i hi to
    : ~ b placed F
    : ~ i k 0
    ~ < k ( vec_len [i] . m room ) {
        : i a ( vec_at [i] . m room k )
        : i b + a ( vec_at [i] . m room + k 1 )
        ? | < b lo > a hi {
            ? & > a hi ! placed {
                ( vec_push [i] out lo )
                ( vec_push [i] out - hi lo )
                = placed T
            } {}
            ( vec_push [i] out a )
            ( vec_push [i] out - b a )
        } {
            ? < a lo { = lo a } {}
            ? > b hi { = hi b } {}
        }
        = k + k 2
    }
    ? ! placed {
        ( vec_push [i] out lo )
        ( vec_push [i] out - hi lo )
    } {}
    = . m room out
    // what lies at the lower edge goes back to the untouched part
    ? & > ( vec_len [i] . m room ) 0 == ( vec_at [i] . m room 0 ) . m mmap_cur {
        = . m mmap_cur + . m mmap_cur ( vec_at [i] . m room 1 )
        ?? ( vec_remove [i] . m room 0 ) { T _ → {} F → {} }
        ?? ( vec_remove [i] . m room 0 ) { T _ → {} F → {} }
    } {}
}

// [from, to) is taken, whatever part of it was free
@ room_sub inout Machine m i from i to → v {
    // out of the untouched part: what is above it there is a stretch now
    ? & < from . m mmap_cur > to . m brk_cur {
        : i edge . m mmap_cur
        = . m mmap_cur ? < from . m brk_cur . m brk_cur from
        ? < to edge { ( room_add m to edge ) } {}
    } {}
    ? == ( vec_len [i] . m room ) 0 { ^ v } {}
    : ( Vec i ) out ( vec_new [i] )
    : ~ i k 0
    ~ < k ( vec_len [i] . m room ) {
        : i a ( vec_at [i] . m room k )
        : i b + a ( vec_at [i] . m room + k 1 )
        : i left ? < b from b from
        ? > left a {
            ( vec_push [i] out a )
            ( vec_push [i] out - left a )
        } {}
        : i right ? > a to a to
        ? > b right {
            ( vec_push [i] out right )
            ( vec_push [i] out - b right )
        } {}
        = k + k 2
    }
    = . m room out
}

// `need` bytes, whole pages: from the highest stretch that has them, or from
// the untouched part; -1 when there is no room.
@ room_take inout Machine m i need → i {
    : ~ i k - ( vec_len [i] . m room ) 2
    ~ >= k 0 {
        : i a ( vec_at [i] . m room k )
        : i n ( vec_at [i] . m room + k 1 )
        ? >= n need {
            : i at - + a n need
            ( room_sub m at + at need )
            ^ at
        } {}
        = k - k 2
    }
    : i cur - . m mmap_cur need
    ? | < cur . m brk_cur < cur 65536 { ^ -1 } {}
    = . m mmap_cur cur
    ^ cur
}
