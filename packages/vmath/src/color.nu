// vmath/color.nu — colour as linear light, Rec. 709 primaries, in a V3.

$ `stdlib/std/float.nu`
$ `vec.nu`

@ srgb_to_linear f c → f {
    ? <= c 0.04045 { ^ / c 12.92 } {}
    ^ ( float_pow / + c 0.055 1.055 2.4 )
}

@ linear_to_srgb f c → f {
    ? <= c 0.0031308 { ^ * c 12.92 } {}
    ^ - * 1.055 ( float_pow c / 1.0 2.4 ) 0.055
}

// Linear light of an sRGB colour written 0xRRGGBB.
@ rgb_hex i c → V3 {
    ^ @ V3 {
        ( srgb_to_linear / # f & >> c 16 255 255.0 )
        ( srgb_to_linear / # f & >> c 8 255 255.0 )
        ( srgb_to_linear / # f & c 255 255.0 )
    }
}

@ luminance V3 c → f { ^ + + * 0.2126 . c x * 0.7152 . c y * 0.0722 . c z }

// The colour of a black body of `kelvin` (1667 … 25000, else the nearer end), luminance 1: the
// CIE daylight and Planckian loci in xy (Kim et al.), through XYZ.
@ blackbody f kelvin → V3 {
    : f t ( f_clamp kelvin 1667.0 25000.0 )
    : f a / 1000.0 t
    : f a2 * a a
    : f a3 * a2 a
    : f x ? < t 4000.0
    + + + * -0.2661239 a3 * -0.2343589 a2 * 0.8776956 a 0.17991
    + + + * -3.0258469 a3 * 2.1070379 a2 * 0.2226347 a 0.24039
    : f x2 * x x
    : f x3 * x2 x
    : f y ? < t 2222.0
    - + + * -1.1063814 x3 * -1.3481102 x2 * 2.18555832 x 0.20219683
    ? < t 4000.0
    - + + * -0.9549476 x3 * -1.37418593 x2 * 2.09137015 x 0.16748867
    - + + * 3.081758 x3 * -5.8733867 x2 * 3.75112997 x 0.37001483
    : f cx / x y
    : f cz / - - 1.0 x y y
    : V3 rgb @ V3 {
        ( f_max 0.0 + + * 3.2404542 cx -1.5371385 * -0.4985314 cz )
        ( f_max 0.0 + + * -0.969266 cx 1.8760108 * 0.041556 cz )
        ( f_max 0.0 + + * 0.0556434 cx -0.2040259 * 1.0572252 cz )
    }
    ^ ( v3_scale rgb / 1.0 ( luminance rgb ) )
}
