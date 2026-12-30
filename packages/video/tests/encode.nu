// packages/video/tests/encode.nu — a random film through the H.264 encoder.
//
//   encode <seed> <out.264> <threads>
//
// The seed picks the size, the quality, how far apart the key pictures are
// and what is to be seen: noise, even planes, slow gradients, things that
// move by fractions of a sample, cuts, fades, a picture that stands still.
// Writes the stream as bare NAL units (annex B), and prints the size, then for
// each picture in the order they are shown a sum over the samples the encoder
// takes a decoder to have. tests/encode_matrix.py asks decoders.

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/float.nu`
$ `../src/h264_enc.nu`

: Dice { i s }

@ roll inout Dice d i n → i {
    = . d s & + * . d s 6364136223846793005 1442695040888963407 9223372036854775807
    ^ % >> . d s 24 n
}

// What one stretch of the film shows.
: Scene { i kind i a i b i c i dx i dy }

@ scene inout Dice d → Scene { ^ @ Scene { ( roll d 7 ) ( roll d 200 ) + 1 ( roll d 60 ) + 1 ( roll d 40 ) - ( roll d 33 ) 16 - ( roll d 33 ) 16 } }

// A smooth texture at a place in quarters of a sample.
@ texture i x i y Scene s → i {
    ^ + 110 # i + * 60.0 ( sin / # f x # f + 6 . s b ) * 45.0 ( sin / # f + y >> x 2 # f + 5 . s c )
}

@ sample Scene s i k i x i y inout Dice d → i {
    : i v ? == . s kind 0 ( roll d 256 )
    ? == . s kind 1 + 16 . s a
    ? == . s kind 2 + + 16 / . s a 4 / + x * 2 y . s c
    ? == . s kind 3 ( texture + * 4 x * k . s dx + * 4 y * k . s dy s )
    ? == . s kind 4 ? & < % + x * k . s dx 64 24 < % + y * k . s dy 48 20 + 180 % x 40 ( texture * 4 x * 4 y s )
    ? == . s kind 5 / * ( texture * 4 x * 4 y s ) ? > k 12 12 k 12
    + ( texture * 4 x * 4 y s ) - ( roll d 9 ) 4
    ^ ? < v 0 0 ? > v 255 255 v
}

@ start ( Vec u ) v → v { ( vec_push [u] v 0 ) ( vec_push [u] v 0 ) ( vec_push [u] v 0 ) ( vec_push [u] v 1 ) }

@ line i x → v { ( nurl_print ( nurl_str_int x ) ) ( nurl_print `\n` ) }

@ take inout E4Encoder e ( Vec u ) out ( Vec i ) sums → v {
    : ~ b more T
    ~ more {
        ?? ( h264_packet e ) {
            T p → {
                ( start out ) ( vec_extend [u] out . p data )
                ~ <= ( vec_len [i] sums ) . p at { ( vec_push [i] sums 0 ) }
                ( vec_put [i] sums . p at . p check )
            }
            F → { = more F }
        }
    }
}

@ main → i {
    ? < ( nurl_argc ) 4 { ( nurl_print `encode <seed> <out.264> <threads>\n` ) ^ 2 } {}
    : ~ Dice d @ Dice { + 77 * 7919 ( nurl_str_to_int ( nurl_argv 1 ) ) }
    ( roll d 2 )
    : i w + 2 ( roll d ? == 0 ( roll d 3 ) 40 300 )
    : i h + 2 ( roll d ? == 0 ( roll d 3 ) 40 200 )
    : i n + 1 ( roll d ? == 0 ( roll d 4 ) 70 22 )
    : f crf # f + 1 ( roll d 51 )
    : i keyint ? == 0 ( roll d 3 ) + 1 ( roll d 12 ) 250
    : ~ E4Encoder e ( h264_encoder w h 25 1 @ E4How { crf ( nurl_str_to_int ( nurl_argv 3 ) ) keyint 2 T } )
    : ( Vec u ) out ( vec_new [u] )
    ( start out ) ( vec_extend [u] out . e sps )
    ( start out ) ( vec_extend [u] out . e pps )
    : ( Vec i ) sums ( vec_new [i] )
    : ~ Scene s ( scene d )
    : ~ i from 0
    : ~ i k 0
    ~ < k n {
        ? & > k from == 0 ( roll d 14 ) { = s ( scene d ) = from k } {}
        : ( Vec u ) one ( vec_new [u] )
        : ~ i y 0
        ~ < y h { : ~ i x 0 ~ < x w { ( vec_push [u] one # u ( sample s - k from x y d ) ) = x + x 1 } = y + y 1 }
        : ~ i c 0
        ~ < c 2 {
            = y 0
            ~ < y / + h 1 2 {
                : ~ i x 0
                ~ < x / + w 1 2 { ( vec_push [u] one # u + 64 / ( sample s - k from * x + 2 c * y 2 d ) 2 ) = x + x 1 }
                = y + y 1
            }
            = c + c 1
        }
        ( h264_push_planes e one )
        ( take e out sums )
        = k + k 1
    }
    ( h264_end e )
    ( take e out sums )
    ( line ( h264_side w ) ) ( line ( h264_side h ) )
    ~ x sums { ( line x ) }
    ?? ( write_file_bytes ( nurl_argv 2 ) out ) { T _ → { ^ 0 } F _ → { ^ 1 } }
}
