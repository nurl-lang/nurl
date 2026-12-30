// nn.nu: convolutions, matrix products, LSTM, softmax, norms, resizing, STFT.
//
// A convolution, a matrix product and an LSTM step are the same work: rows of
// numbers, each times a weight, added up (v_rows). What differs is where the
// rows lie. Every row is walked in runs of a multiple of 16, so buffers carry
// a few spare zeros at the end and no loop has a slow tail.
//
// The op_ functions are held to what ops.nu says of its own: live tensors of
// any type and shape, the main thread, a result for the caller to drop.

$ `tensor.nu`
$ `math.nu`
$ `onnx.nu`

: i TILE 256

inline @ up16 i n → i { ^ & + n 15 ~ 15 }

// Outputs a thread takes at once.
@ share i n → i { ^ ( imax 1 / n * 4 g_threads ) }

// ── convolution ──────────────────────────────────────────────────────

// SAFETY: `a` is a live Node.
raw @ __check_steps * Node a → v {
    ( need & & > . a stride 0 > . a dil 0 & >= . a pad0 0 >= . a pad1 0 `a convolution with a step or padding below what it can be` )
    ( need & & & <= . a stride REACH <= . a dil REACH & <= . a pad0 REACH <= . a pad1 REACH & >= . a outpad 0 <= . a outpad REACH `a convolution with a longer reach than the program takes` )
}

// SAFETY: the padded input is no shorter than the taps reach, so tap k of
// output t, at k dil + t s, lies in it; a run rounded up to 16 ends in the
// zeros behind. Each piece of outputs writes its own rows. `bias` may be null.
raw @ op_conv * Ten x * Ten w * Ten bias * Node a → *Ten {
    ( need & & & == . x nd 3 == . w nd 3 == ( dim x 0 ) 1 == . a group 1 `a convolution that is not 1-D, one item, one group` )
    ( __check_steps a )
    : i ch ( dim x 1 )
    : i len ( dim x 2 )
    : i outs ( dim w 0 )
    : i taps ( dim w 2 )
    ( need == ch ( dim w 1 ) `a convolution whose weights do not fit` )
    : i s . a stride
    : i dil . a dil
    : i wide + + len . a pad0 . a pad1
    ( need & >= taps 1 > wide * dil - taps 1 `a convolution that reaches further than its input` )
    ( need | == # i bias 0 == . bias n outs `a convolution whose bias does not fit` )
    : i m + / - - wide * dil - taps 1 1 s 1
    : *Ten t ( ten_3 1 outs m )
    // The input with its padding in place.
    : i pw ( up16 + wide 16 )
    : *f32 px # *f32 ( buf_get * 4 ( times ch pw ) )
    : *f32 from ( tf x )
    : ~ i c 0
    ~ < c ch {
        : *f32 row ( fat px * c pw )
        ( nurl_memset # s row 0 * 4 pw )
        ( copy_bytes # *u ( fat row . a pad0 ) # *u ( fat from * c len ) * 4 len )
        = c + c 1
    }
    // One row for each channel and tap: output t takes its element t.
    : i rows * ch taps
    : *i at ( words rows )
    : i gw ( up16 m )
    : *f32 gx ? == s 1 # *f32 0 # *f32 ( buf_get * 4 ( times rows gw ) )
    = c 0
    ~ < c rows {
        : *f32 row ( fat px + * / c taps pw * dil % c taps )
        ? == s 1 { = . at c # i row } {
            : *f32 g ( fat gx * c gw )
            : ~ i k 0
            ~ < k m { = . g k . row * k s = k + k 1 }
            ~ < k gw { = . g k # f32 0.0 = k + k 1 }
            = . at c # i g
        }
        = c + c 1
    }
    : *f32 wt ( tf w )
    : *f32 out ( tf t )
    : *f32 bs ? == # i bias 0 # *f32 0 ( tf bias )
    // Two dozen channels at a time stay in the first cache with the outputs
    // they are added to.
    : i group * 24 taps
    ( par outs ( share outs ) \ i lo i hi → v {
        : *f32 y ( floats * TILE - hi lo )
        : ~ i from 0
        ~ < from m {
            : i n ( imin TILE - m from )
            : i nn ( up16 n )
            : ~ i o lo
            ~ < o hi {
                ( v_fill ( fat y * TILE - o lo ) ? == # i bs 0 # f32 0.0 . bs o nn )
                = o + o 1
            }
            : ~ i r 0
            ~ < r rows {
                : i some ( imin group - rows r )
                = o lo
                ~ < o hi {
                    ( v_rows ( fat y * TILE - o lo ) ( iat at r ) from ( fat wt + * o rows r ) some nn )
                    = o + o 1
                }
                = r + r some
            }
            = o lo
            ~ < o hi {
                ( copy_bytes # *u ( fat out + * o m from ) # *u ( fat y * TILE - o lo ) * 4 n )
                = o + o 1
            }
            = from + from n
        }
        ( drop_floats y )
    } )
    ( buf_drop # *u px )
    ? == s 1 {} { ( buf_drop # *u gx ) }
    ( drop_words at )
    ^ t
}

// The transpose: input t reaches the outputs t s - pad … + taps. For one
// output and one tap, the channels are added up first and laid out after.
// SAFETY: the weights are [channels, outputs of a group, taps], which the index
// into `wt` follows; an input's place in the output is compared with `m` before
// it is written. Each piece has its own `sum` and `wv`. `bias` may be null.
raw @ op_conv_transpose * Ten x * Ten w * Ten bias * Node a → *Ten {
    ( need & & & == . x nd 3 == . w nd 3 == ( dim x 0 ) 1 == . a dil 1 `a transposed convolution of an unknown form` )
    ( __check_steps a )
    : i ch ( dim x 1 )
    : i len ( dim x 2 )
    : i each ( dim w 1 )
    : i taps ( dim w 2 )
    : i group . a group
    ( need & == ch ( dim w 0 ) >= len 1 `a transposed convolution whose weights do not fit` )
    ( need | == group 1 & == group ch == each 1 `a transposed convolution in groups of several channels` )
    : b alone & == group ch > ch 1
    : i outs * each group
    : i s . a stride
    : i pad . a pad0
    ( need | == # i bias 0 == . bias n outs `a transposed convolution whose bias does not fit` )
    : i m + + - - * - len 1 s pad . a pad1 taps . a outpad
    : *Ten t ( ten_3 1 outs m )
    : i pw ( up16 len )
    : *f32 px # *f32 ( buf_get * 4 ( times ch pw ) )
    : *f32 from ( tf x )
    : *i at ( words ch )
    : ~ i c 0
    ~ < c ch {
        : *f32 row ( fat px * c pw )
        ( nurl_memset # s ( fat row len ) 0 * 4 - pw len )
        ( copy_bytes # *u row # *u ( fat from * c len ) * 4 len )
        = . at c # i row
        = c + c 1
    }
    : *f32 wt ( tf w )
    : *f32 out ( tf t )
    : *f32 bs ? == # i bias 0 # *f32 0 ( tf bias )
    ( par outs ( share outs ) \ i lo i hi → v {
        : *f32 sum ( floats pw )
        : *f32 wv ( floats ch )
        : ~ i o lo
        ~ < o hi {
            : *f32 y ( fat out * o m )
            ( v_fill y ? == # i bs 0 # f32 0.0 . bs o m )
            : ~ i k 0
            ~ < k taps {
                ( v_fill sum # f32 0.0 pw )
                ? alone { ( v_axpy sum # *f32 . at o . wt + * o taps k pw ) } {
                    : ~ i q 0
                    ~ < q ch { = . wv q . wt + * + * q each o taps k = q + q 1 }
                    : ~ i f0 0
                    ~ < f0 pw {
                        : i n ( imin TILE - pw f0 )
                        ( v_rows ( fat sum f0 ) at f0 wv ch n )
                        = f0 + f0 n
                    }
                }
                : ~ i j 0
                : ~ i to - k pad
                ~ < j len {
                    ? & >= to 0 < to m { = . y to + . y to . sum j } {}
                    = j + j 1
                    = to + to s
                }
                = k + k 1
            }
            = o + o 1
        }
        ( drop_floats sum )
        ( drop_floats wv )
    } )
    ( buf_drop # *u px )
    ( drop_words at )
    ^ t
}

// ── matrix products ──────────────────────────────────────────────────

// Rows lo … hi of Y = A B. B's rows (n wide, their addresses in `rows`) are
// taken 64 at a time, so that they stay in the cache for all rows of A.
// SAFETY: op_matmul calls it with `hi` rows of `n` at `y` and of `depth` at `a`,
// and `depth` addresses of rows of `n`; no other thread has its rows of `y`.
raw @ __mm_rows * f32 y * f32 a * i rows i depth i n i lo i hi → v {
    ( nurl_memset # s ( fat y * lo n ) 0 * 4 * n - hi lo )
    : ~ i p 0
    ~ < p depth {
        : i m ( imin 64 - depth p )
        : ~ i r lo
        ~ < r hi {
            ( v_rows ( fat y * r n ) ( iat rows p ) 0 ( fat a + * r depth p ) m n )
            = r + r 1
        }
        = p + p m
    }
}

// SAFETY: `a` is batch m x depth and `b` many depth x n, by their shapes, with
// `many` 1 or batch. `rows` has an address for each row of `b`, or of its copy
// `pb`, whose rows are `w` long; `py` is as wide.
raw @ op_matmul * Ten a * Ten b → *Ten {
    : i m ( dim_end a 2 )
    : i depth ( dim_end a 1 )
    : i n ( dim_end b 1 )
    ( need & & & >= . a nd 2 >= . b nd 2 == depth ( dim_end b 2 ) == . a dt F32 `a matrix product of an unknown form` )
    ( need & > depth 0 > n 0 `a matrix product of nothing` )
    : *Ten t ( ten_head F32 ( imax . a nd . b nd ) )
    : *i d . t d
    : ~ i k 3
    : ~ i batch 1
    ~ <= k . t nd {
        : i p ? <= k . a nd ( dim_end a k ) 1
        : i q ? <= k . b nd ( dim_end b k ) 1
        ( need | == p q == q 1 `a matrix product of an unknown form` )
        = . d - . t nd k p
        = batch * batch p
        = k + k 1
    }
    = . d - . t nd 2 m
    = . d - . t nd 1 n
    ( ten_room t )
    : i many / . b n * depth n
    ( need | == many 1 == many batch `a matrix product of an unknown form` )
    : *f32 y ( tf t )
    : *f32 u ( tf a )
    : *f32 v ( tf b )
    ? < n 8 {
        // A few columns: one sum for each element.
        : *f32 col ( floats ( times many * n depth ) )
        : ~ i g 0
        ~ < g many {
            : ~ i j 0
            ~ < j n {
                : ~ i p 0
                ~ < p depth { = . col + * + * g n j depth p . v + * + * g depth p n j = p + p 1 }
                = j + j 1
            }
            = g + g 1
        }
        ( par * batch m 512 \ i lo i hi → v {
            : ~ i r lo
            ~ < r hi {
                : i g ? == many 1 0 / r m
                : ~ i j 0
                ~ < j n {
                    = . y + * r n j # f32 ( v_dot ( fat u * r depth ) ( fat col * + * g n j depth ) depth )
                    = j + j 1
                }
                = r + r 1
            }
        } )
        ( drop_floats col )
        ^ t
    } {}
    // B with its rows made a multiple of 16 long, unless they are.
    : i w ( up16 n )
    : b as_is == w n
    : *f32 pb ? as_is v ( floats ( times * many depth w ) )
    : *i rows ( words * many depth )
    : ~ i r 0
    ~ < r * many depth {
        ? as_is {} { ( copy_bytes # *u ( fat pb * r w ) # *u ( fat v * r n ) * 4 n ) }
        = . rows r # i ( fat pb * r w )
        = r + r 1
    }
    : *f32 py ? as_is y ( floats ( times * batch m w ) )
    ? == batch 1 {
        ( par m ( share m ) \ i lo i hi → v { ( __mm_rows py u rows depth w lo hi ) } )
    } {
        ( par batch 1 \ i lo i hi → v {
            : ~ i g lo
            ~ < g hi {
                ( __mm_rows ( fat py * * g m w ) ( fat u * * g m depth ) ( iat rows ? == many 1 0 * g depth ) depth w 0 m )
                = g + g 1
            }
        } )
    }
    ? as_is {} {
        = r 0
        ~ < r * batch m {
            ( copy_bytes # *u ( fat y * r n ) # *u ( fat py * r w ) * 4 n )
            = r + r 1
        }
        ( drop_floats pb )
        ( drop_floats py )
    }
    ( drop_words rows )
    ^ t
}

// A B' + c, the only form the model has.
// SAFETY: `a` is m x depth, `b` n x depth and `c` n long, by their shapes.
raw @ op_gemm * Ten a * Ten b * Ten c * Node z → *Ten {
    ( need & & & == . z transa 0 == . z transb 1 == . z alpha 1.0 == . z beta 1.0 `a Gemm of an unknown form` )
    : i m ( dim a 0 )
    : i depth ( dim a 1 )
    : i n ( dim b 0 )
    ( need & & & == . a nd 2 == . b nd 2 == depth ( dim b 1 ) == . c n n `a Gemm of an unknown form` )
    : *Ten t ( ten_head F32 2 )
    : *i d . t d
    = . d 0 m
    = . d 1 n
    ( ten_room t )
    : *f32 y ( tf t )
    : *f32 cs ( tf c )
    : ~ i r 0
    ~ < r m {
        : ~ i j 0
        ~ < j n {
            = . y + * r n j # f32 + # f . cs j ( v_dot ( fat ( tf a ) * r depth ) ( fat ( tf b ) * j depth ) depth )
            = j + j 1
        }
        = r + r 1
    }
    ^ t
}

// ── LSTM ─────────────────────────────────────────────────────────────

// One direction. ONNX keeps the gates in the order input, output, forget,
// cell; all four are worked out at once as one row of 4 h.
// SAFETY: op_lstm has checked the shapes: `x` is steps x width, `w` 4 h x width,
// `r` 4 h x h, `b` 8 h, `h0`, `c0`, `hn` and `cn` h, and `y` has h elements at
// every `stride`. The other direction writes other parts of `y`, `hn` and `cn`.
raw @ __lstm_way * f32 x i steps i width i h * f32 w * f32 r * f32 b * f32 h0 * f32 c0 b back * f32 y i stride * f32 hn * f32 cn → v {
    : i g * 4 h
    // The weights by column, so that an input scales a row.
    : *f32 cols ( floats * + width h g )
    : *i at ( words + width h )
    : ~ i j 0
    ~ < j width {
        : *f32 to ( fat cols * j g )
        : ~ i k 0
        ~ < k g { = . to k . w + * k width j = k + k 1 }
        = . at j # i to
        = j + j 1
    }
    = j 0
    ~ < j h {
        : *f32 to ( fat cols * + width j g )
        : ~ i k 0
        ~ < k g { = . to k . r + * k h j = k + k 1 }
        = . at + width j # i to
        = j + j 1
    }
    : *f32 base ( floats g )
    = j 0
    ~ < j g { = . base j + . b j . b + g j = j + j 1 }
    ( copy_bytes # *u hn # *u h0 * 4 h )
    ( copy_bytes # *u cn # *u c0 * 4 h )
    : *f32 z ( floats g )
    : *f32 gate ( floats g )
    : ~ i step 0
    ~ < step steps {
        : i now ? back - - steps 1 step step
        ( copy_bytes # *u z # *u base * 4 g )
        ( v_rows z at 0 ( fat x * now width ) width g )
        ( v_rows z ( iat at width ) 0 hn h g )
        ( v_sigmoid gate z * 3 h )
        ( v_tanh ( fat gate * 3 h ) ( fat z * 3 h ) h )
        // c = f c + i c~, h = o tanh c
        : *f32 gi gate
        : *f32 go ( fat gate h )
        : *f32 gf ( fat gate * 2 h )
        : *f32 gc ( fat gate * 3 h )
        = j 0
        ~ < j h { = . cn j + * . gf j . cn j * . gi j . gc j = j + j 1 }
        ( v_tanh hn cn h )
        ( v_mul hn hn 1 go 1 h )
        ( copy_bytes # *u ( fat y * now stride ) # *u hn * 4 h )
        = step + step 1
    }
    ( drop_floats cols )
    ( drop_words at )
    ( drop_floats base )
    ( drop_floats z )
    ( drop_floats gate )
}

// SAFETY: every input has the shape ONNX gives it for this `h` and `width`, so
// direction q's part starts q parts in. `res` is run_graph's array of 8.
raw @ op_lstm * Ten x * Ten w * Ten r * Ten b * Ten h0 * Ten c0 * Node a * i res → v {
    : i steps ( dim x 0 )
    : i width ( dim x 2 )
    : i h . a hidden
    ( need & & & == . x nd 3 == . w nd 3 == . r nd 3 == . h0 nd 3 `an LSTM of an unknown form` )
    // (`h` first: the weights' shape then bounds it, and no product overflows)
    ( need & & > h 0 == h ( dim r 2 ) == ( dim r 1 ) * 4 ( dim r 2 ) `an LSTM whose weights do not fit` )
    ( need & & == ( dim r 0 ) 2 == ( dim w 0 ) 2 & == ( dim w 1 ) * 4 h == ( dim w 2 ) width `an LSTM whose weights do not fit` )
    ( need & & & == ( dim x 1 ) 1 == . b n * 16 h == . h0 n * 2 h == . c0 n * 2 h `an LSTM of an unknown form` )
    : *Ten y ( ten_head F32 4 )
    : *i d . y d
    = . d 0 steps
    = . d 1 2
    = . d 2 1
    = . d 3 h
    ( ten_room y )
    : *Ten hn ( ten_3 2 1 h )
    : *Ten cn ( ten_3 2 1 h )
    ( par 2 1 \ i lo i hi → v {
        : ~ i q lo
        ~ < q hi {
            ( __lstm_way ( tf x ) steps width h
            ( fat ( tf w ) * * * q 4 h width ) ( fat ( tf r ) * * * q 4 h h ) ( fat ( tf b ) * * q 8 h )
            ( fat ( tf h0 ) * q h ) ( fat ( tf c0 ) * q h ) == q 1
            ( fat ( tf y ) * q h ) * 2 h ( fat ( tf hn ) * q h ) ( fat ( tf cn ) * q h ) )
            = q + q 1
        }
    } )
    = . res 0 # i y
    = . res 1 # i hn
    = . res 2 # i cn
}

// ── softmax and layer norm, along the last axis ──────────────────────

// SAFETY: a row of `m` is read and the same row of `t` written, by one thread.
raw @ op_softmax * Ten a i axis → *Ten {
    ( need == ( axis_of a axis ) - . a nd 1 `a softmax along an axis that is not the last` )
    : *Ten t ( ten_like a F32 )
    : i m ( dim_end a 1 )
    ( need > m 0 `a softmax of nothing` )
    ( par / . a n m ( imax 1 / 4096 m ) \ i lo i hi → v {
        : ~ i r lo
        ~ < r hi {
            : *f32 x ( fat ( tf a ) * r m )
            : *f32 y ( fat ( tf t ) * r m )
            : ~ f32 top . x 0
            : ~ i k 1
            ~ < k m { ? > . x k top { = top . x k } {} = k + k 1 }
            : *f32 cell ( floats 2 )
            = . cell 0 top
            ( v_sub y x 1 cell 0 m )
            ( v_exp y y m )
            = . cell 1 # f32 / 1.0 ( v_sum y m )
            ( v_mul y y 1 ( fat cell 1 ) 0 m )
            ( drop_floats cell )
            = r + r 1
        }
    } )
    ^ t
}

// SAFETY: as op_softmax; `scale` and `bias` have an element for each of a row's.
raw @ op_layer_norm * Ten a * Ten scale * Ten bias * Node z → *Ten {
    ( need == ( axis_of a . z axis ) - . a nd 1 `a layer norm along an axis that is not the last` )
    : *Ten t ( ten_like a F32 )
    : i m ( dim_end a 1 )
    ( need & & > m 0 == . scale n m == . bias n m `a layer norm whose weights do not fit` )
    : *f32 sc ( tf scale )
    : *f32 bs ( tf bias )
    ( par / . a n m ( imax 1 / 4096 m ) \ i lo i hi → v {
        : ~ i r lo
        ~ < r hi {
            : *f32 x ( fat ( tf a ) * r m )
            : *f32 y ( fat ( tf t ) * r m )
            : f mean / ( v_sum x m ) # f m
            : ~ f var 0.0
            : ~ i k 0
            ~ < k m { : f e - # f . x k mean = var + var * e e = k + k 1 }
            : f by / 1.0 ( m_sqrt + / var # f m . z eps )
            = k 0
            ~ < k m { = . y k # f32 + * * - # f . x k mean by # f . sc k # f . bs k = k + k 1 }
            = r + r 1
        }
    } )
    ^ t
}

// ── resizing the last axis ───────────────────────────────────────────

// SAFETY: there is a scale for every axis, and the last is above 0; `left` and
// `right` are held to 0 … m - 1, and `m` is at least 1.
raw @ op_resize * Ten a * Ten scales * Node z → *Ten {
    ( need & >= . a nd 1 == . scales n . a nd `a resize without a scale for every axis` )
    : *f32 sc ( tf scales )
    : *Ten t ( ten_head F32 . a nd )
    : *i d . t d
    : ~ i k 0
    ~ < k . a nd {
        ( need | == k - . a nd 1 == # f . sc k 1.0 `a resize of an axis that is not the last` )
        = . d k ( m_trunc # f * # f32 ( dim a k ) . sc k )
        = k + k 1
    }
    ( ten_room t )
    : f32 by . sc - . a nd 1
    : i m ( dim_end a 1 )
    : i n ( dim_end t 1 )
    ( need & > m 0 > # f by 0.0 `a resize of nothing, or to nothing` )
    : i outer / . a n m
    // Where each output lies in the input, worked out in f32 as ONNX says.
    : *i left ( words n )
    : *i right ( words n )
    : *f32 wl ( floats n )
    : *f32 wr ( floats n )
    : f32 half 0.5
    : f32 zero 0.0
    : b linear == . z linear 1
    = k 0
    ~ < k n {
        ? linear {
            : f32 at - / + # f32 k half by half
            : f32 lo ? < at zero zero at
            : f32 top # f32 - m 1
            : f32 p ? > lo top top lo
            : i a1 ( imin ( m_trunc # f p ) - m 1 )
            : i a2 ( imin + a1 1 - m 1 )
            = . left k a1
            = . right k a2
            = . wr k ? == a1 a2 half - p # f32 a1
            = . wl k ? == a1 a2 half - # f32 a2 p
        } { = . left k ( imin ( m_trunc # f / # f32 k by ) - m 1 ) }
        = k + k 1
    }
    ( par outer ( imax 1 / GRAIN2 n ) \ i lo i hi → v {
        : ~ i r lo
        ~ < r hi {
            : *f32 x ( fat ( tf a ) * r m )
            : *f32 y ( fat ( tf t ) * r n )
            : ~ i q 0
            ? linear {
                ~ < q n { = . y q + * . wl q . x . left q * . wr q . x . right q = q + q 1 }
            } {
                ~ < q n { = . y q . x . left q = q + q 1 }
            }
            = r + r 1
        }
    } )
    ( drop_words left )
    ( drop_words right )
    ( drop_floats wl )
    ( drop_floats wr )
    ^ t
}

: i GRAIN2 32768
