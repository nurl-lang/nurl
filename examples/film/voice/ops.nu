// ops.nu: the graph's shape, element and index operations.
//
// Anything that reads its inputs in a pattern of steps (broadcasting, a
// transpose, a slice, an expand) goes through one Plan: the output's
// dimensions, and for each input the step it takes along every one of them.

$ `tensor.nu`
$ `math.nu`
$ `onnx.nu`

: i GRAIN 32768

// `d`, `sa`, `sb` and `sc` have MAXD words each, of which `r` count; `n` is the
// product of `d`.
raw : Plan { i r i n * i d * i sa * i sb * i sc }

// What every op_ function below asks of its caller, run_node: the tensors it is
// given are live, their number and types being what the model file says and so
// checked here before they are relied on; and it runs on the main thread. The
// tensor it returns is the caller's to drop.

// SAFETY: the block holds the Plan and four times MAXD words. The caller has
// `nd` dimensions of a tensor at `dims`, so at most MAXD, and hands the plan to
// plan_free or plan_copy.
raw @ plan_new i nd * i dims → *Plan {
    : *Plan p # *Plan ( nurl_zalloc + Z Plan * 32 MAXD )
    : *i d # *i + # i p Z Plan
    = . p d d
    = . p sa ( iat d MAXD )
    = . p sb ( iat d * 2 MAXD )
    = . p sc ( iat d * 3 MAXD )
    = . p r nd
    : ~ i n 1
    : ~ i k 0
    ~ < k nd { = . d k . dims k = n * n . dims k = k + k 1 }
    = . p n n
    ^ p
}

// SAFETY: `p` came from plan_new and is not used again.
raw @ plan_free * Plan p → v { ( nurl_free # s p ) }

// The steps of `t` read as if it had the plan's shape: its last dimension is
// the plan's last, and one of size 1 is read again and again.
// SAFETY: `st` is one of the plan's step arrays. The caller has checked that
// `t` has no more dimensions than the plan, each the plan's or 1; then no index
// reaches past `t`, and a packed plan's last step is 0 or 1.
raw @ plan_bcast * Plan p * i st * Ten t → v {
    : ~ i step 1
    : ~ i k 1
    ~ <= k . t nd {
        : i m ( dim_end t k )
        = . st - . p r k ? == m 1 0 step
        = step * step m
        = k + k 1
    }
}

// Drop dimensions of size 1 and join neighbours every input walks through
// in one go, so the last dimension is as long as it can be.
// SAFETY: `p` came from plan_new. `w` never passes `k`, so every write is to a
// place already read; an empty result becomes one dimension of size 1.
raw @ plan_pack * Plan p → v {
    : *i d . p d
    : *i a . p sa
    : *i b . p sb
    : *i c . p sc
    : ~ i w 0
    : ~ i k 0
    ~ < k . p r {
        : i m . d k
        ? == m 1 {} {
            : i q - w 1
            ? & & & > w 0 == . a q * . a k m == . b q * . b k m == . c q * . c k m {
                = . d q * . d q m
                = . a q . a k
                = . b q . b k
                = . c q . c k
            } {
                = . d w m
                = . a w . a k
                = . b w . b k
                = . c w . c k
                = w + w 1
            }
        }
        = k + k 1
    }
    ? == w 0 {
        = . d 0 1
        = . a 0 0
        = . b 0 0
        = . c 0 0
        = w 1
    } {}
    = . p r w
}

// row out a b c n, for every run along the last dimension: where it starts in
// the output and in each input, and its length. Threads share the runs.
// SAFETY: `p` is packed, so `r` is at least 1, and its steps keep every index
// inside the input they belong to. The runs do not overlap in the output, so
// `row` may write its own from several threads; it reads the inputs only.
raw @ plan_run * Plan p ( @ v i i i i i ) row → v {
    : i last - . p r 1
    : *i d . p d
    : *i sa . p sa
    : *i sb . p sb
    : *i sc . p sc
    : i inner . d last
    ( par . p n GRAIN \ i lo i hi → v {
        : ~ i at lo
        ~ < at hi {
            : i col % at inner
            : ~ i rest / at inner
            : ~ i a * col . sa last
            : ~ i b * col . sb last
            : ~ i c * col . sc last
            : ~ i k - last 1
            ~ >= k 0 {
                : i x % rest . d k
                = rest / rest . d k
                = a + a * x . sa k
                = b + b * x . sb k
                = c + c * x . sc k
                = k - k 1
            }
            : i m ( imin - inner col - hi at )
            ( row at a b c m )
            = at + at m
        }
    } )
}

// ── inputs ───────────────────────────────────────────────────────────

// Input `k` of a node, which it cannot do without.
// SAFETY: `args` is run_graph's array of 8 addresses, and k < 8.
raw @ arg * i args i k → *Ten {
    ( need != . args k 0 `an operation without one of its inputs` )
    ^ # *Ten . args k
}

// ── copies ───────────────────────────────────────────────────────────

// SAFETY: the caller has room for `n` elements of `size` bytes at `y`, and
// elements 0, step … (n - 1) step at `x`.
raw @ copy_step * u y * u x i step i size i n → v {
    ? == step 1 { ( copy_bytes y x * n size ) ^ } {}
    : ~ i k 0
    ?? size {
        4 → {
            : *i32 to # *i32 y
            : *i32 from # *i32 x
            ~ < k n { = . to k . from * k step = k + k 1 }
        }
        8 → {
            : *i to # *i y
            : *i from # *i x
            ~ < k n { = . to k . from * k step = k + k 1 }
        }
        _ → { ~ < k n { = . y k . x * k step = k + k 1 } }
    }
}

// The plan's first input, from element `base` on, copied into `t`.
// SAFETY: `t` has the plan's shape and `x`'s type, and the steps in `sa`, taken
// from `base`, stay inside `x`. An empty plan reads nothing. `p` ends here.
raw @ plan_copy * Plan p * Ten t * Ten x i base → *Ten {
    ( plan_pack p )
    : i size ( dt_size . x dt )
    : i step . . p sa - . p r 1
    : *u to . t p
    : *u from ( uat . x p * base size )
    ? > . p n 0 {
        ( plan_run p \ i o i a i b i c i n → v {
            ( copy_step ( uat to * o size ) ( uat from * a size ) step size n )
        } )
    } {}
    ( plan_free p )
    ^ t
}

// SAFETY: `perm` is null or has 16 words (Node). Each axis of `x` is asked for
// once, so an output index is an index of `x` with its parts in another order.
raw @ op_transpose * Ten x i many * i perm → *Ten {
    ( need == many . x nd `a transpose that does not name every axis` )
    : *i seen ( words MAXD )
    : ~ i q 0
    ~ < q many {
        : i a . perm q
        ( need & & >= a 0 < a many == . seen a 0 `a transpose that does not name every axis once` )
        = . seen a 1
        = q + q 1
    }
    ( drop_words seen )
    : *Ten t ( ten_head . x dt . x nd )
    : *i d . t d
    : *i step ( words MAXD )
    : ~ i s 1
    : ~ i k - . x nd 1
    ~ >= k 0 { = . step k s = s * s ( dim x k ) = k - k 1 }
    = k 0
    ~ < k . x nd { = . d k ( dim x . perm k ) = k + k 1 }
    ( ten_room t )
    : *Plan p ( plan_new . t nd d )
    : *i sa . p sa
    = k 0
    ~ < k . x nd { = . sa k . step . perm k = k + k 1 }
    ( drop_words step )
    ^ ( plan_copy p t x 0 )
}

// SAFETY: ten_head checks the rank before `want` is read. Each dimension of `x`
// is the output's or 1, which is what plan_bcast asks.
raw @ op_expand * Ten x * Ten shape → *Ten {
    : *i want ( ti shape )
    : i nd ( imax . x nd . shape n )
    : *Ten t ( ten_head . x dt nd )
    : *i d . t d
    : ~ i k 1
    ~ <= k nd {
        : i a ? <= k . x nd ( dim_end x k ) 1
        : i b ? <= k . shape n . want - . shape n k 1
        ( need | | == a b == a 1 == b 1 `two shapes that do not fit each other` )
        = . d - nd k ? == b 1 a b
        = k + k 1
    }
    ( ten_room t )
    : *Plan p ( plan_new nd d )
    ( plan_bcast p . p sa x )
    ^ ( plan_copy p t x 0 )
}

// starts, ends, and where they are given axes and steps.
// SAFETY: every start has an end, and an axis and a step unless those are null.
// `d`, `st` and `base` describe a part of `x` after each cut: it is held to the
// dimension as it then is, also where one axis is cut twice.
raw @ op_slice * Ten x * Ten starts * Ten ends * Ten axes * Ten steps → *Ten {
    ( need == . starts n . ends n `a slice with more starts than ends` )
    ? == # i axes 0 {} { ( need == . starts n . axes n `a slice with more starts than axes` ) }
    ? == # i steps 0 {} { ( need == . starts n . steps n `a slice with more starts than steps` ) }
    : *Ten t ( ten_head . x dt . x nd )
    : *i d . t d
    : *i st ( words MAXD )
    : ~ i base 0
    : ~ i s 1
    : ~ i k - . x nd 1
    ~ >= k 0 { = . st k s = s * s ( dim x k ) = . d k ( dim x k ) = k - k 1 }
    : *i from ( ti starts )
    : *i to ( ti ends )
    = k 0
    ~ < k . starts n {
        : *i ax ? == # i axes 0 # *i 0 ( ti axes )
        : *i by ? == # i steps 0 # *i 0 ( ti steps )
        : i a ( axis_of x ? == # i axes 0 k . ax k )
        : i step ? == # i steps 0 1 . by k
        ( need > step 0 `a slice that runs backwards` )
        : i m . d a
        : i lo ( imin m ( imax 0 ? < . from k 0 + m . from k . from k ) )
        : i hi ( imin m ( imax 0 ? < . to k 0 + m . to k . to k ) )
        = . d a ? > hi lo + / - - hi lo 1 step 1 0
        = base + base * lo . st a
        = . st a * . st a step
        = k + k 1
    }
    ( ten_room t )
    : *Plan p ( plan_new . t nd d )
    : *i sa . p sa
    = k 0
    ~ < k . x nd { = . sa k . st k = k + k 1 }
    ( drop_words st )
    ^ ( plan_copy p t x base )
}

// SAFETY: the output has `outer` times `many` times `inner` elements, by its
// shape, and every index into `x` is checked against its dimension.
raw @ op_gather * Ten x * Ten at i axis → *Ten {
    : i a ( axis_of x axis )
    : *Ten t ( ten_head . x dt - + . x nd . at nd 1 )
    : *i d . t d
    : ~ i w 0
    : ~ i k 0
    ~ < k a { = . d w ( dim x k ) = w + w 1 = k + k 1 }
    = k 0
    ~ < k . at nd { = . d w ( dim at k ) = w + w 1 = k + k 1 }
    = k + a 1
    ~ < k . x nd { = . d w ( dim x k ) = w + w 1 = k + k 1 }
    ( ten_room t )
    : i size ( dt_size . x dt )
    : i outer ( span x 0 a )
    : i m ( dim x a )
    : i inner ( span x + a 1 . x nd )
    : *i idx ( ti at )
    : i many . at n
    : ~ i o 0
    ~ < o outer {
        = k 0
        ~ < k many {
            : i j ? < . idx k 0 + m . idx k . idx k
            ( need & >= j 0 < j m `a gather outside its tensor` )
            : i from + * o m j
            : i to + * o many k
            ? & == inner 1 == size 4 {
                : *f32 y ( tf t )
                : *f32 v ( tf x )
                = . y to . v from
            } { ( copy_bytes ( uat . t p * * to inner size ) ( uat . x p * * from inner size ) * inner size ) }
            = k + k 1
        }
        = o + o 1
    }
    ^ t
}

// SAFETY: `args` has `many` addresses of tensors, 0 for one left out. All have
// the first one's type, rank and dimensions but for the axis, so each fills
// its own part of every row of the output.
raw @ op_concat * i args i many i axis → *Ten {
    : *Ten first ( arg args 0 )
    : i a ( axis_of first axis )
    : *Ten t ( ten_head . first dt . first nd )
    : *i d . t d
    : ~ i k 0
    ~ < k . first nd { = . d k ( dim first k ) = k + k 1 }
    = . d a 0
    = k 0
    ~ < k many {
        : *Ten x ( arg args k )
        ( need & == . x dt . first dt == . x nd . first nd `tensors that cannot be joined` )
        : ~ i q 0
        ~ < q . x nd {
            ( need | == q a == ( dim x q ) ( dim first q ) `tensors that cannot be joined` )
            = q + q 1
        }
        = . d a + . d a ( dim x a )
        = k + k 1
    }
    ( ten_room t )
    : i outer ( span t 0 a )
    : i unit * ( span t + a 1 . t nd ) ( dt_size . t dt )
    : i row * unit . d a
    : ~ i at 0
    = k 0
    ~ < k many {
        : *Ten x # *Ten . args k
        : i m * unit ( dim x a )
        : ~ i o 0
        ~ < o outer {
            ( copy_bytes ( uat . t p + at * o row ) ( uat . x p * o m ) m )
            = o + o 1
        }
        = at + at m
        = k + k 1
    }
    ^ t
}

// ── shapes ───────────────────────────────────────────────────────────

// SAFETY: one word is written for each dimension of `x`.
raw @ op_shape * Ten x → *Ten {
    : *Ten t ( ten_1 I64 . x nd )
    : *i p ( ti t )
    : ~ i k 0
    ~ < k . x nd { = . p k ( dim x k ) = k + k 1 }
    ^ t
}

// SAFETY: `d` has MAXD words and the new shape no more; ten_view checks that it
// has `x`'s element count.
raw @ op_reshape * Ten x * Ten shape → *Ten {
    ( need <= . shape n MAXD `a tensor of more than 8 dimensions` )
    : *i want ( ti shape )
    : *i d ( words MAXD )
    : ~ i known 1
    : ~ i open -1
    : ~ i k 0
    ~ < k . shape n {
        : i m ? == . want k 0 ( dim x k ) . want k
        ? < m 0 { = open k } { = . d k m = known * known m }
        = k + k 1
    }
    ? >= open 0 {
        ( need != known 0 `a reshape whose open dimension could be anything` )
        = . d open / . x n known
    } {}
    : *Ten t ( ten_view x . shape n d )
    ( drop_words d )
    ^ t
}

// The axes a squeeze takes out, or an unsqueeze puts in, as flags.
// SAFETY: `axes` is a live tensor. The flags are MAXD words, and each axis is
// checked against `nd`, itself no more. The caller lets the flags go.
raw @ __axis_flags * Ten axes i nd → *i {
    ( need <= nd MAXD `a tensor of more than 8 dimensions` )
    : *i flag ( words MAXD )
    : *i a ( ti axes )
    : ~ i k 0
    ~ < k . axes n {
        : i at ? < . a k 0 + nd . a k . a k
        ( need & >= at 0 < at nd `an axis the tensor does not have` )
        = . flag at 1
        = k + k 1
    }
    ^ flag
}

// SAFETY: `w` counts dimensions `x` has, so `d` has room; ten_view finds an axis
// that is taken out and is not 1.
raw @ op_squeeze * Ten x * Ten axes → *Ten {
    : *i flag ( __axis_flags axes . x nd )
    : *i d ( words MAXD )
    : ~ i w 0
    : ~ i k 0
    ~ < k . x nd {
        ? == . flag k 0 { = . d w ( dim x k ) = w + w 1 } {}
        = k + k 1
    }
    : *Ten t ( ten_view x w d )
    ( drop_words d )
    ( drop_words flag )
    ^ t
}

// SAFETY: __axis_flags has checked that `nd` words are enough. An axis given
// twice asks for a dimension `x` does not have, and `dim` stops it.
raw @ op_unsqueeze * Ten x * Ten axes → *Ten {
    : i nd + . x nd . axes n
    : *i flag ( __axis_flags axes nd )
    : *i d ( words MAXD )
    : ~ i r 0
    : ~ i k 0
    ~ < k nd {
        ? == . flag k 0 { = . d k ( dim x r ) = r + r 1 } { = . d k 1 }
        = k + k 1
    }
    : *Ten t ( ten_view x nd d )
    ( drop_words d )
    ( drop_words flag )
    ^ t
}

// ── two operands ─────────────────────────────────────────────────────

: i ADD 1
: i SUB 2
: i MUL 3
: i DIV 4
: i LESS 5
: i GREATER 6
: i GREATER_EQ 7
: i EQUAL 8
: i AND 9

// The shape two operands make together, as a head without a buffer.
// SAFETY: both are live tensors or heads. Each of their dimensions is the
// result's or 1, which is what plan_bcast asks. The caller gives the head to
// ten_room or to nurl_free.
raw @ bcast_head i dt * Ten a * Ten b → *Ten {
    : i nd ( imax . a nd . b nd )
    : *Ten t ( ten_head dt nd )
    : *i d . t d
    : ~ i k 1
    ~ <= k nd {
        : i m ? <= k . a nd ( dim_end a k ) 1
        : i q ? <= k . b nd ( dim_end b k ) 1
        ( need | | == m q == m 1 == q 1 `two shapes that do not fit each other` )
        = . d - nd k ? == m 1 q m
        = k + k 1
    }
    ^ t
}

// An element as a double: every type here fits (shapes are below 2^53).
// SAFETY: `t` is a live tensor and 0 <= k < its `n`; the type is asked here.
raw @ num_at * Ten t i k → f {
    ? == . t dt F32 { : *f32 p # *f32 . t p ^ # f . p k } {}
    ? == . t dt I64 { : *i p # *i . t p ^ # f . p k } {}
    : *u p . t p
    ^ # f # i . p k
}

// SAFETY: bcast_head has made the output's shape from both, so a run of `n` from
// `i0`, `i1` and `o` lies inside `a`, `b` and `t`. A comparison writes bytes;
// the rest have one type, which tf or ti asks for.
raw @ op_binary i op * Ten a * Ten b → *Ten {
    : b whole >= op LESS
    ( need | whole == . a dt . b dt `two operands of different types` )
    : *Ten t ( ten_room ( bcast_head ? whole BOOL . a dt a b ) )
    ? == . t n 0 { ^ t } {}
    : *Plan p ( plan_new . t nd . t d )
    ( plan_bcast p . p sa a )
    ( plan_bcast p . p sb b )
    ( plan_pack p )
    : i sa . . p sa - . p r 1
    : i sb . . p sb - . p r 1
    ? whole {
        : *u y . t p
        ( plan_run p \ i o i i0 i i1 i _c i n → v {
            : ~ i k 0
            ~ < k n {
                : f u ( num_at a + i0 * k sa )
                : f v ( num_at b + i1 * k sb )
                : b r ?? op { LESS → < u v GREATER → > u v GREATER_EQ → >= u v EQUAL → == u v _ → & != u 0.0 != v 0.0 }
                = . y + o k ? r # u 1 # u 0
                = k + k 1
            }
        } )
    } ? == . a dt F32 {
        : *f32 y ( tf t )
        : *f32 u ( tf a )
        : *f32 v ( tf b )
        ( plan_run p \ i o i i0 i i1 i _c i n → v {
            ?? op {
                ADD → ( v_add ( fat y o ) ( fat u i0 ) sa ( fat v i1 ) sb n )
                SUB → ( v_sub ( fat y o ) ( fat u i0 ) sa ( fat v i1 ) sb n )
                MUL → ( v_mul ( fat y o ) ( fat u i0 ) sa ( fat v i1 ) sb n )
                _ → ( v_div ( fat y o ) ( fat u i0 ) sa ( fat v i1 ) sb n )
            }
        } )
    } {
        : *i y ( ti t )
        : *i u ( ti a )
        : *i v ( ti b )
        ( plan_run p \ i o i i0 i i1 i _c i n → v {
            : ~ i k 0
            ~ < k n {
                : i m . u + i0 * k sa
                : i q . v + i1 * k sb
                = . y + o k ?? op { ADD → + m q SUB → - m q MUL → * m q _ → / m q }
                = k + k 1
            }
        } )
    }
    ( plan_free p )
    ^ t
}

// Whole powers, which are the only ones the model takes.
// SAFETY: `t` has `a`'s shape, and par keeps lo and hi within its elements.
raw @ op_pow * Ten a * Ten e → *Ten {
    ( need & == . e n 1 == . a dt F32 `a power that is not one number` )
    : f x ( num_at e 0 )
    ( need | == x 2.0 == x 3.0 `a power other than 2 and 3` )
    : *Ten t ( ten_like a F32 )
    : *f32 y ( tf t )
    : *f32 u ( tf a )
    ( par . a n GRAIN \ i lo i hi → v {
        ( v_mul ( fat y lo ) ( fat u lo ) 1 ( fat u lo ) 1 - hi lo )
        ? == x 3.0 { ( v_mul ( fat y lo ) ( fat y lo ) 1 ( fat u lo ) 1 - hi lo ) } {}
    } )
    ^ t
}

// SAFETY: as op_binary, with three inputs; `c` is bytes, and `a` and `b` have
// one type.
raw @ op_where * Ten c * Ten a * Ten b → *Ten {
    ( need & == . c dt BOOL == . a dt . b dt `a choice between values of an unknown type` )
    : *Ten ab ( bcast_head . a dt a b )
    : *Ten t ( ten_room ( bcast_head . a dt ab c ) )
    ( nurl_free # s ab )
    : *Plan p ( plan_new . t nd . t d )
    ( plan_bcast p . p sa a )
    ( plan_bcast p . p sb b )
    ( plan_bcast p . p sc c )
    ( plan_pack p )
    : i last - . p r 1
    : i sa . . p sa last
    : i sb . . p sb last
    : i sc . . p sc last
    : *u flag . c p
    : b wide == . a dt I64
    ( need | wide == . a dt F32 `a choice between values of an unknown type` )
    ( plan_run p \ i o i i0 i i1 i i2 i n → v {
        : ~ i k 0
        ? wide {
            : *i y ( ti t )
            : *i u ( ti a )
            : *i v ( ti b )
            ~ < k n { = . y + o k ? != # i . flag + i2 * k sc 0 . u + i0 * k sa . v + i1 * k sb = k + k 1 }
        } {
            : *f32 y ( tf t )
            : *f32 u ( tf a )
            : *f32 v ( tf b )
            ~ < k n { = . y + o k ? != # i . flag + i2 * k sc 0 . u + i0 * k sa . v + i1 * k sb = k + k 1 }
        }
    } )
    ( plan_free p )
    ^ t
}

// ── one operand ──────────────────────────────────────────────────────

: i SIN 1
: i COS 2
: i EXP 3
: i TANH 4
: i SIGMOID 5
: i ATAN 6
: i SQRT 7
: i FLOOR 8
: i ROUND 9
: i LEAKY 10

// SAFETY: as op_pow: both have `a`'s element count.
raw @ op_unary i op * Ten a f alpha → *Ten {
    ( need == . a dt F32 `a function of something that is not a float` )
    : *Ten t ( ten_like a F32 )
    : *f32 to ( tf t )
    : *f32 from ( tf a )
    : f32 slope # f32 alpha
    ( par . a n 8192 \ i lo i hi → v {
        : *f32 y ( fat to lo )
        : *f32 x ( fat from lo )
        : i n - hi lo
        ?? op {
            SIN → ( v_sin y x n )
            COS → ( v_cos y x n )
            EXP → ( v_exp y x n )
            TANH → ( v_tanh y x n )
            SIGMOID → ( v_sigmoid y x n )
            ATAN → ( v_atan y x n )
            SQRT → ( v_sqrt y x n )
            FLOOR → ( v_floor y x n )
            ROUND → ( v_round y x n )
            _ → ( v_leaky y x slope n )
        }
    } )
    ^ t
}

// SAFETY: `lo` and `hi` are null or a tensor whose first element is there; `t`
// has `a`'s shape.
raw @ op_clip * Ten a * Ten lo * Ten hi → *Ten {
    ? == # i lo 0 {} { ( need == . lo n 1 `a limit that is not one number` ) }
    ? == # i hi 0 {} { ( need == . hi n 1 `a limit that is not one number` ) }
    : *Ten t ( ten_like a F32 )
    : *f32 y ( tf t )
    : *f32 x ( tf a )
    : ~ i k 0
    ~ < k . a n {
        : ~ f v # f . x k
        ? & != # i lo 0 { < v ( num_at lo 0 ) } { = v ( num_at lo 0 ) } {}
        ? & != # i hi 0 { > v ( num_at hi 0 ) } { = v ( num_at hi 0 ) } {}
        = . y k # f32 v
        = k + k 1
    }
    ^ t
}

// SAFETY: `t` has `a`'s element count and the type each branch writes.
raw @ op_cast * Ten a i to → *Ten {
    ( need | | == to F32 == to I64 == to BOOL `a cast to an unknown type` )
    ? == to . a dt { ^ ( ten_view a . a nd . a d ) } {}
    : *Ten t ( ten_like a to )
    : ~ i k 0
    ~ < k . a n {
        : f v ( num_at a k )
        ?? to {
            F32 → { : *f32 y ( tf t ) = . y k # f32 v }
            I64 → { : *i y ( ti t ) = . y k ( m_trunc v ) }
            _ → { : *u y . t p = . y k ? != v 0.0 # u 1 # u 0 }
        }
        = k + k 1
    }
    ^ t
}

// ── sums, ranges, indices ────────────────────────────────────────────

// Sum or mean along the last axis, in double.
// SAFETY: `a` has `m` elements for each of `t`'s: `t` has its shape without the
// last dimension.
raw @ op_reduce * Ten a * Ten axes b mean i keep → *Ten {
    ( need & == . axes n 1 == ( axis_of a . ( ti axes ) 0 ) - . a nd 1 `a sum along an axis that is not the last` )
    : *Ten t ( ten_head F32 ? != keep 0 . a nd - . a nd 1 )
    : *i d . t d
    : ~ i k 0
    ~ < k - . a nd 1 { = . d k ( dim a k ) = k + k 1 }
    ? != keep 0 { = . d - . a nd 1 1 } {}
    ( ten_room t )
    : i m ( dim_end a 1 )
    : *f32 y ( tf t )
    : *f32 x ( tf a )
    ( par . t n ( imax 1 / GRAIN ( imax m 1 ) ) \ i lo i hi → v {
        : ~ i r lo
        ~ < r hi {
            : f total ( v_sum ( fat x * r m ) m )
            = . y r # f32 ? mean / total # f m total
            = r + r 1
        }
    } )
    ^ t
}

// SAFETY: `t` has `a`'s shape and type; an element that is not in the first
// `inner` of its step has one `inner` before it.
raw @ op_cumsum * Ten a * Ten axis → *Ten {
    ( need == . axis n 1 `a running sum along an axis that is not one number` )
    : i ax ( axis_of a . ( ti axis ) 0 )
    : i m ( dim a ax )
    : i inner ( span a + ax 1 . a nd )
    : *Ten t ( ten_like a . a dt )
    : i step * m inner
    : ~ i k 0
    ~ < k . a n {
        : b head < % k step inner
        ? == . a dt F32 {
            : *f32 y ( tf t )
            : *f32 x ( tf a )
            = . y k ? head . x k + . y - k inner . x k
        } {
            : *i y ( ti t )
            : *i x ( ti a )
            = . y k ? head . x k + . y - k inner . x k
        }
        = k + k 1
    }
    ^ t
}

// SAFETY: each of the three is one number, and as many are written as ten_1 has
// made room for.
raw @ op_range * Ten from * Ten to * Ten by → *Ten {
    ( need & & == . from n 1 == . to n 1 == . by n 1 `a range whose ends are not one number` )
    : i a . ( ti from ) 0
    : i z . ( ti to ) 0
    : i s . ( ti by ) 0
    ( need > s 0 `a range that runs backwards` )
    : *Ten t ( ten_1 I64 ? > z a / + - z a - s 1 s 0 )
    : *i y ( ti t )
    : ~ i k 0
    ~ < k . t n { = . y k + a * k s = k + k 1 }
    ^ t
}

// SAFETY: ten_new checks the rank before it reads `shape`, and the dimensions;
// `n` elements of the type asked for are written.
raw @ op_fill * Ten shape f value i dt → *Ten {
    : *Ten t ( ten_new dt . shape n ( ti shape ) )
    ? == dt F32 { ( v_fill ( tf t ) # f32 value . t n ) } {
        : *i y ( ti t )
        : ~ i k 0
        ~ < k . t n { = . y k ( m_trunc value ) = k + k 1 }
    }
    ^ t
}

// SAFETY: `y` has `nd` rows of `many`, and `w` is below `many`: the second pass
// finds what the first has counted.
raw @ op_nonzero * Ten a → *Ten {
    : ~ i many 0
    : ~ i k 0
    ~ < k . a n { ? != ( num_at a k ) 0.0 { = many + many 1 } {} = k + k 1 }
    : *Ten t ( ten_head I64 2 )
    : *i d . t d
    = . d 0 . a nd
    = . d 1 many
    ( ten_room t )
    : *i y ( ti t )
    : ~ i w 0
    = k 0
    ~ < k . a n {
        ? != ( num_at a k ) 0.0 {
            : ~ i rest k
            : ~ i q - . a nd 1
            ~ >= q 0 {
                = . y + * q many w % rest ( dim a q )
                = rest / rest ( dim a q )
                = q - q 1
            }
            = w + w 1
        } {}
        = k + k 1
    }
    ^ t
}

// SAFETY: there is an update of `unit` elements for each index, of `a`'s type,
// and each index is checked against its dimension, so `to` is the number of a
// whole unit of `t`.
raw @ op_scatter * Ten a * Ten at * Ten up → *Ten {
    : *Ten t ( ten_like a . a dt )
    : i size ( dt_size . a dt )
    ( copy_bytes . t p . a p * . a n size )
    : i depth ( dim_end at 1 )
    : i many / . at n ( imax depth 1 )
    : i unit ( span a depth . a nd )
    ( need & & <= depth . a nd == . up dt . a dt == . up n ( times many unit ) `a scatter whose updates do not fit` )
    : *i idx ( ti at )
    : ~ i k 0
    ~ < k many {
        : ~ i to 0
        : ~ i q 0
        ~ < q depth {
            : i j . idx + * k depth q
            : i m ( dim a q )
            : i jj ? < j 0 + j m j
            ( need & >= jj 0 < jj m `a scatter outside its tensor` )
            = to + * to m jj
            = q + q 1
        }
        ( copy_bytes ( uat . t p * * to unit size ) ( uat . up p * * k unit size ) * unit size )
        = k + k 1
    }
    ^ t
}

// The last axis made longer by its own mirror image.
// SAFETY: `pads` has two numbers for each axis. `left` and `right` are below
// `m`, so the mirror image is read inside the row it belongs to, and a row of
// `t` is left + m + right long.
raw @ op_pad_reflect * Ten a * Ten pads → *Ten {
    : *i pad ( ti pads )
    : i nd . a nd
    ( need & >= nd 1 == . pads n * 2 nd `padding that does not fit the tensor` )
    : ~ i k 0
    ~ < k - nd 1 {
        ( need & == . pad k 0 == . pad + nd k 0 `padding of an axis that is not the last` )
        = k + k 1
    }
    : i left . pad - nd 1
    : i right . pad - * 2 nd 1
    : i m ( dim_end a 1 )
    ( need & & & >= left 0 >= right 0 < left m < right m `padding longer than what it mirrors` )
    : *Ten t ( ten_head F32 nd )
    : *i d . t d
    = k 0
    ~ < k nd { = . d k ( dim a k ) = k + k 1 }
    : i w + m + left right
    = . d - nd 1 w
    ( ten_room t )
    : i outer ( span a 0 - nd 1 )
    : ~ i o 0
    ~ < o outer {
        : *f32 x ( fat ( tf a ) * o m )
        : *f32 y ( fat ( tf t ) * o w )
        ( copy_bytes # *u ( fat y left ) # *u x * 4 m )
        = k 0
        ~ < k left { = . y k . x - left k = k + k 1 }
        = k 0
        ~ < k right { = . y + + left m k . x - - m 2 k = k + k 1 }
        = o + o 1
    }
    ^ t
}
