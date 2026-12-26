// image/jpeg_std.nu — what every JPEG codec knows by heart.
//
// The zigzag order and the Huffman tables of T.81 Annex K, for the encoder,
// which writes them, and for the decoder, which falls back on them: a
// Motion JPEG frame, above all a webcam's, often leaves them out.

$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `core.nu`

// A list of decimal numbers in a string, as integers.
@ jpeg_ints s txt → ( Vec i ) {
    : ( Vec u ) b ( vec_new [u] )
    ( bytes_extend_str b txt )
    : i n ( vec_len [u] b )
    : ( Vec i ) out ( vec_new [i] )
    : ~ i p 0
    ~ < p n {
        : i c ( _byte b p )
        ? & >= c 48 <= c 57 {
            : ~ i v 0
            ~ & < p n & >= ( _byte b p ) 48 <= ( _byte b p ) 57 {
                = v + * v 10 - ( _byte b p ) 48
                = p + p 1
            }
            ( vec_push [i] out v )
        } { = p + p 1 }
    }
    ^ out
}

// Zigzag place to natural order. Sixteen more places past the end all mean
// the last coefficient, where a damaged run may land.
@ jpeg_zigzag → ( Vec i ) {
    : ( Vec i ) z ( vec_with_cap [i] 80 )
    : ~ i d 0
    // along the anti-diagonals, up and to the right on even ones
    ~ < d 15 {
        : ~ i k 0
        ~ <= k d {
            : i row ? == & d 1 0 - d k k
            : i col - d row
            ? & < row 8 < col 8 { ( vec_push [i] z + * row 8 col ) } {}
            = k + k 1
        }
        = d + d 1
    }
    ~ < ( vec_len [i] z ) 80 { ( vec_push [i] z 63 ) }
    ^ z
}

// Huffman table `t`: 0 and 1 the DC ones of luma and chroma, 4 and 5 the AC
// ones. How many codes there are of each length from 1 to 16.
@ jpeg_std_bits i t → ( Vec i ) {
    ^ ( jpeg_ints ? == t 0 `0 1 5 1 1 1 1 1 1 0 0 0 0 0 0 0` ? == t 1 `0 3 1 1 1 1 1 1 1 1 1 0 0 0 0 0` ? == t 4 `0 2 1 3 3 2 4 3 5 5 4 4 0 0 1 125` `0 2 1 2 4 4 3 4 7 5 4 4 0 1 2 119` )
}

// The symbols, shortest code first.
@ jpeg_std_symbols i t → ( Vec i ) {
    ? < t 4 { ^ ( jpeg_ints `0 1 2 3 4 5 6 7 8 9 10 11` ) } {}
    ? == t 4 {
        ^ ( jpeg_ints `1 2 3 0 4 17 5 18 33 49 65 6 19 81 97 7 34 113 20 50 129 145 161 8 35 66 177 193 21 82 209 240 36 51 98 114 130 9 10 22 23 24 25 26 37 38 39 40 41 42 52 53 54 55 56 57 58 67 68 69 70 71 72 73 74 83 84 85 86 87 88 89 90 99 100 101 102 103 104 105 106 115 116 117 118 119 120 121 122 131 132 133 134 135 136 137 138 146 147 148 149 150 151 152 153 154 162 163 164 165 166 167 168 169 170 178 179 180 181 182 183 184 185 186 194 195 196 197 198 199 200 201 202 210 211 212 213 214 215 216 217 218 225 226 227 228 229 230 231 232 233 234 241 242 243 244 245 246 247 248 249 250` )
    } {}
    ^ ( jpeg_ints `0 1 2 3 17 4 5 33 49 6 18 65 81 7 97 113 19 34 50 129 8 20 66 145 161 177 193 9 35 51 82 240 21 98 114 209 10 22 36 52 225 37 241 23 24 25 26 38 39 40 41 42 53 54 55 56 57 58 67 68 69 70 71 72 73 74 83 84 85 86 87 88 89 90 99 100 101 102 103 104 105 106 115 116 117 118 119 120 121 122 130 131 132 133 134 135 136 137 138 146 147 148 149 150 151 152 153 154 162 163 164 165 166 167 168 169 170 178 179 180 181 182 183 184 185 186 194 195 196 197 198 199 200 201 202 210 211 212 213 214 215 216 217 218 226 227 228 229 230 231 232 233 234 242 243 244 245 246 247 248 249 250` )
}
