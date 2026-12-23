// A global f32 keeps the sign of a zero: written, and left of a value too
// small for the type.
: f32 g_minus -0.0
: f32 g_tiny -1.0e-60
: f32 g_plus 0.0

@ sign f32 z → i { ^ ? < / # f32 1.0 z # f32 0.0 -1 1 }

@ main → i {
    ( nurl_println_int ( sign g_minus ) )
    ( nurl_println_int ( sign g_tiny ) )
    ( nurl_println_int ( sign g_plus ) )
    ^ 0
}
