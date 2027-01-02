// scene3d/field.nu — the surface round what a function says is inside: for what has no edges and no
// simple shape, such as a hand, a root or a stone.

$ `stdlib/core/vec.nu`
$ `scene.nu`

// The surface where `how` is zero, within a box: `how` is below zero inside and grows outwards, about as
// fast as one goes. Cells of `cell` along each edge; one vertex lies in each cell that the surface goes
// through, so what is thinner than a cell is lost. It is closed where it does not reach the box. Normals
// come from `how` itself.
@ shape_field V3 lo V3 hi f cell ( @ f V3 ) how → Part {
    : ~ Part p ( part_new -1 )
    : i nx + 1 ( __cells - . hi x . lo x cell )
    : i ny + 1 ( __cells - . hi y . lo y cell )
    : i nz + 1 ( __cells - . hi z . lo z cell )
    : i row nx
    : i sheet * nx ny
    : ~ ( Vec f32 ) at ( vec_with_cap [f32] * sheet nz )
    : ~ i c 0
    ~ < c nz {
        : ~ i b 0
        ~ < b ny {
            : ~ i a 0
            ~ < a nx { ( vec_push [f32] at # f32 ( how ( __corner lo cell a b c ) ) ) = a + a 1 }
            = b + b 1
        }
        = c + c 1
    }
    // a vertex for each cell that has corners on both sides: the middle of where its edges are cut
    : ~ ( Vec i ) of ( vec_with_cap [i] * sheet nz )
    ~ < ( vec_len [i] of ) * sheet nz { ( vec_push [i] of -1 ) }
    = c 0
    ~ < c - nz 1 {
        : ~ i b 0
        ~ < b - ny 1 {
            : ~ i a 0
            ~ < a - nx 1 {
                : i k + + * c sheet * b row a
                : ~ V3 sum ( v3_zero )
                : ~ i cuts 0
                : ~ i e 0
                ~ < e 12 {
                    : i dir / e 4
                    : i u % e 2
                    : i v / % e 4 2
                    // (an edge along `dir`, `u` and `v` to the side of the cell's first corner)
                    : i ea ?? dir { 0 → 0 1 → v _ → u }
                    : i eb ?? dir { 0 → u 1 → 0 _ → v }
                    : i ec ?? dir { 0 → v 1 → u _ → 0 }
                    : i from + k + + * ec sheet * eb row ea
                    : f f0 # f ( vec_at [f32] at from )
                    : f f1 # f ( vec_at [f32] at + from ?? dir { 0 → 1 1 → row _ → sheet } )
                    ? != < f0 0.0 < f1 0.0 {
                        : f t / f0 - f0 f1
                        = sum ( v3_add sum ( v3 + # f ea ? == dir 0 t 0.0 + # f eb ? == dir 1 t 0.0 + # f ec ? == dir 2 t 0.0 ) )
                        = cuts + cuts 1
                    } {}
                    = e + e 1
                }
                ? > cuts 0 {
                    : V3 q ( v3_add ( __corner lo cell a b c ) ( v3_scale sum / cell # f cuts ) )
                    ( vec_set [i] of k ( part_vertex p q ( __outwards how q * 0.5 cell ) 0.0 0.0 ) )
                } {}
                = a + a 1
            }
            = b + b 1
        }
        = c + c 1
    }
    // …and a face for each edge that is cut, between the four cells round it
    = c 0
    ~ < c - nz 1 {
        : ~ i b 0
        ~ < b - ny 1 {
            : ~ i a 0
            ~ < a - nx 1 {
                : i k + + * c sheet * b row a
                : b in < # f ( vec_at [f32] at k ) 0.0
                ? & & > b 0 > c 0 != in < # f ( vec_at [f32] at + k 1 ) 0.0 { ( __face p of in k row sheet ) } {}
                ? & & > c 0 > a 0 != in < # f ( vec_at [f32] at + k row ) 0.0 { ( __face p of in k sheet 1 ) } {}
                ? & & > a 0 > b 0 != in < # f ( vec_at [f32] at + k sheet ) 0.0 { ( __face p of in k 1 row ) } {}
                = a + a 1
            }
            = b + b 1
        }
        = c + c 1
    }
    ^ p
}

@ __cells f long f cell → i { : i n # i ( float_ceil / long cell ) ^ ? < n 1 1 n }

@ __corner V3 lo f cell i a i b i c → V3 { ^ @ V3 { + . lo x * cell # f a + . lo y * cell # f b + . lo z * cell # f c } }

// Which way `how` grows.
@ __outwards ( @ f V3 ) how V3 q f e → V3 {
    ^ ( v3_unit @ V3 {
        - ( how @ V3 { + . q x e . q y . q z } ) ( how @ V3 { - . q x e . q y . q z } )
        - ( how @ V3 { . q x + . q y e . q z } ) ( how @ V3 { . q x - . q y e . q z } )
        - ( how @ V3 { . q x . q y + . q z e } ) ( how @ V3 { . q x . q y - . q z e } )
    } )
}

// The four cells round an edge that begins at `k`; `u` and `v` are steps along the two other axes.
@ __face inout Part p ( Vec i ) of b in i k i u i v → v {
    : i a ( vec_at [i] of - - k u v )
    : i b2 ( vec_at [i] of - k v )
    : i c ( vec_at [i] of k )
    : i d ( vec_at [i] of - k u )
    ? in { ( part_quad p a b2 c d ) } { ( part_quad p a d c b2 ) }
}
