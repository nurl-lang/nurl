// fluid3d/tests/check.nu — what must hold, on whatever backend there is: small boxes, so
// that the CPU gets through them too. `tests/measure.nu` has the numbers of large ones.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/hash_xxh64.nu`
$ `stdlib/std/float.nu`
$ `src/fluid3d.nu`

: ~ i g_fail 0

@ ok s name b good → v {
    ( nurl_print ? good `ok   ` `FAIL ` )
    ( nurl_println name )
    ? good {} { = g_fail + g_fail 1 }
}

@ say s name f x → v { ( nurl_print `     ` ) ( nurl_print name ) ( nurl_print ` ` ) ( nurl_println ( nurl_str_float x ) ) }

@ near f a f b f tol → b { ^ <= ( float_abs - a b ) tol }

@ saved ! v String r → b { ^ ?? r { T _v → T F e → { ( nurl_println ( string_data e ) ) ^ F } } }

@ bits_of GpuKit kit GkBuf b i n → i { ^ ( xxh64_slice ( gpu_bytes_f32 ( slice_from_vec [f32] ( fl_download kit b n ) ) ) 0 ) }

// ── sums and orders ──

@ orders GpuKit kit → v {
    : i n 20011
    : ( Vec f32 ) keys ( vec_new [f32] )
    : ( Vec f32 ) vals ( vec_new [f32] )
    : ~ i k 0
    ~ < k n { ( vec_push [f32] keys ( bits_to_f32 & 65535 >> ( hash_mix k ) 7 ) ) ( vec_push [f32] vals ( bits_to_f32 k ) ) = k + k 1 }
    : GkBuf a ( fl_f32 kit n )
    : GkBuf b ( fl_f32 kit n )
    : b _u & ( fl_upload kit a keys ) ( fl_upload kit b vals )
    : Sorter s ( sorter_new kit n )
    : ~ b good ( fl_sort kit s a b n 16 )
    : ( Vec f32 ) ks ( fl_download kit a n )
    : ( Vec f32 ) vs ( fl_download kit b n )
    = k 0
    ~ < k n {
        : i me ( f32_to_bits ( vec_at [f32] ks k ) )
        : i from ( f32_to_bits ( vec_at [f32] vs k ) )
        ? != me ( f32_to_bits ( vec_at [f32] keys from ) ) { = good F } {}
        ? > k 0 {
            : i was ( f32_to_bits ( vec_at [f32] ks - k 1 ) )
            ? | < me was & == me was < from ( f32_to_bits ( vec_at [f32] vs - k 1 ) ) { = good F } {}
        } {}
        = k + k 1
    }
    ( ok `keys in order, equal ones as they came` good )
    = good & ( fl_upload kit a keys ) ( fl_scan kit a ( fl_f32 kit n ) n )
    : ( Vec f32 ) sums ( fl_download kit a n )
    : ~ i sum 0
    = k 0
    ~ < k n { ? != sum ( f32_to_bits ( vec_at [f32] sums k ) ) { = good F } {} = sum + sum ( f32_to_bits ( vec_at [f32] keys k ) ) = k + k 1 }
    ( ok `running sums` good )
}

// ── solids ──

@ solids GpuKit kit → v {
    : Cast c ( cast_of ( shape_sphere 0.5 48 ) 0.05 )
    : ~ f worst 0.0
    : ~ i k 0
    ~ < k ( vec_len [f32] . c d ) {
        : V3 p ( v3_mad . c from ( v3 # f % k . c nx # f % / k . c nx . c ny # f / k * . c nx . c ny ) . c cell )
        : f d - ( v3_len p ) 0.5
        ? < ( float_abs d ) 0.08 { = worst ( f_max worst ( float_abs - d # f ( vec_at [f32] . c d k ) ) ) } {}
        = k + k 1
    }
    ( say `a ball's mesh as distances, off by at most (m)` worst )
    ( ok `a mesh as distances` < worst 0.004 )
}

// ── smoke ──

// A vortex that fills a closed box stands still: u = sin x cos y, v = -cos x sin y.
@ vortex GpuKit kit → v {
    : f cell / PI 32.0
    : ~ Smoke s ( smoke_new kit ( v3_zero ) ( v3 PI PI * 16.0 cell ) cell )
    = . s sides ( sides_closed )
    = . s curl 0.0
    = . s keen 1.0
    : i m ( faces_n . s nx . s ny . s nz )
    : ( Vec f32 ) u ( vec_zeroed [f32] m )
    : ( Vec f32 ) v ( vec_zeroed [f32] m )
    : ~ i k 0
    ~ < k m {
        : f x * cell # f % k + . s nx 1
        : f y * cell # f % / k + . s nx 1 + . s ny 1
        ? < y - PI * 0.5 cell { ( vec_put [f32] u k # f32 * ( float_sin x ) ( float_cos + y * 0.5 cell ) ) } {}
        ? < x - PI * 0.5 cell { ( vec_put [f32] v k # f32 * -1.0 * ( float_cos + x * 0.5 cell ) ( float_sin y ) ) } {}
        = k + k 1
    }
    : b _z & & ( fl_fill kit . s w m 0.0 ) ( fl_fill kit . s q * 64 * 256 * 8 1 0.0 ) ( fl_fill kit . s p * * . s nx . s ny . s nz 0.0 )
    : b _q ( fl_fill kit . s q * 4 * * . s nx . s ny . s nz 0.0 )
    : b _u & ( fl_upload kit . s u u ) ( fl_upload kit . s v v )
    = . s steps 1
    : f e0 . ( smoke_totals s ) kinetic
    : ~ b good T
    = k 0
    ~ < k 20 { = good & good ( smoke_once s 0.05 ) = k + k 1 }
    : f e1 . ( smoke_totals s ) kinetic
    : ( Vec f32 ) u1 ( fl_download kit . s u m )
    : ~ f sum 0.0
    : ~ f all 0.0
    = k 0
    ~ < k m { : f a # f ( vec_at [f32] u k ) : f d - # f ( vec_at [f32] u1 k ) a = sum + sum * d d = all + all * a a = k + k 1 }
    ( say `Taylor-Green after 1 s: energy left` / e1 e0 )
    ( say `and how far off the velocities are` ( float_sqrt / sum all ) )
    ( ok `a standing vortex stands` & & good > / e1 e0 0.97 < ( float_sqrt / sum all ) 0.03 )
}

@ small_smoke GpuKit kit → Smoke {
    : ~ Smoke s ( smoke_new kit ( v3 -0.5 0.0 -0.5 ) ( v3 1.0 1.0 1.0 ) / 1.0 32.0 )
    : ~ Puff p ( puff_new ( v3 0.0 0.15 0.0 ) 0.12 )
    = . p heat 300.0
    : i _p ( smoke_puff s p )
    ^ s
}

@ smokes GpuKit kit s work → v {
    : ~ Smoke s ( small_smoke kit )
    : ~ Obstacles o ( obstacles_new )
    : i ball ( obstacles_ball o ( v3 0.05 0.55 0.0 ) 0.12 )
    : ~ b good ( smoke_obstacles s o )
    : ~ i k 0
    ~ < k 8 { = good & good ( smoke_step s / 1.0 24.0 ) = k + k 1 }
    ( ok `smoke about a ball` good )
    : f div ( smoke_divergence s )
    ( say `divergence left (1/s)` div )
    ( say `beside the speed over a cell` / div / ( smoke_speed s ) . s cell )
    ( ok `the pressure takes the divergence out` & >= div 0.0 < div 0.05 )
    ( ok `hot smoke rises` > ( smoke_speed s ) 0.3 )
    // again, and from a file half way
    : ~ Smoke t ( small_smoke kit )
    = good ( smoke_obstacles t o )
    = k 0
    ~ < k 4 { = good & good ( smoke_step t / 1.0 24.0 ) = k + k 1 }
    : ~ String file ( fl_join work `/smoke.f3d` )
    = good & good ( saved ( smoke_save t ( string_data file ) ) )
    : ~ Smoke r ( small_smoke kit )
    = good & & good ( smoke_obstacles r o ) ( saved ( smoke_load r ( string_data file ) ) )
    ~ < k 8 { = good & & good ( smoke_step t / 1.0 24.0 ) ( smoke_step r / 1.0 24.0 ) = k + k 1 }
    : i n * 4 * * . s nx . s ny . s nz
    : i h ( bits_of kit . s q n )
    ( ok `the same smoke twice, bit for bit` & good == h ( bits_of kit . t q n ) )
    ( ok `and from a file half way` == h ( bits_of kit . r q n ) )
    // a moving ball
    = k 0
    ~ < k 4 {
        ( obstacles_move o ball ( aff_move ( v3 0.05 - 0.55 * 0.02 # f k 0.0 ) ) / 1.0 24.0 )
        = good & & good ( smoke_obstacles s o ) ( smoke_step s / 1.0 24.0 )
        = k + k 1
    }
    ( ok `a ball that moves through it` & good < ( smoke_divergence s ) 0.05 )
    // no source, no loss: what is in a closed box stays
    : ~ Smoke c ( small_smoke kit )
    = . c sides ( sides_closed )
    = . c fade 0.0
    = . c cool 0.0
    = . c glowing 0.0
    = good ( smoke_step c 0.1 )
    ( vec_clear [Puff] . c puffs )
    : SmokeTotals t0 ( smoke_totals c )
    = k 0
    ~ < k 12 { = good & good ( smoke_step c / 1.0 24.0 ) = k + k 1 }
    : SmokeTotals t1 ( smoke_totals c )
    ( say `smoke left after half a second in a closed box` / . t1 smoke . t0 smoke )
    ( say `heat` / . t1 heat . t0 heat )
    ( ok `smoke and heat stay` & & good ( near / . t1 smoke . t0 smoke 1.0 0.08 ) ( near / . t1 heat . t0 heat 1.0 0.08 ) )
    // the box after the smoke
    : ~ Smoke f ( smoke_new kit ( v3 -1.0 0.0 -0.5 ) ( v3 2.0 1.0 1.0 ) / 1.0 32.0 )
    : ~ Puff pf ( puff_new ( v3 0.0 0.15 0.0 ) 0.12 )
    = . pf heat 300.0
    : i _pf ( smoke_puff f pf )
    = good T
    = k 0
    ~ < k 6 { = good & good ( smoke_step f / 1.0 24.0 ) = k + k 1 }
    : SmokeTotals f0 ( smoke_totals f )
    = good & good ( smoke_fit f 0.15 @ Box3 { ( v3 -3.0 0.0 -3.0 ) ( v3 3.0 4.0 3.0 ) } )
    : SmokeTotals f1 ( smoke_totals f )
    ( say `cells of the box, before 65536, after` # f * * . f nx . f ny . f nz )
    ( ok `a box that fits holds the same` & & good < * * . f nx . f ny . f nz 65536 ( near / . f1 smoke . f0 smoke 1.0 0.001 ) )
    ( ok `and goes on` ( smoke_step f / 1.0 24.0 ) )
    // fire
    : ~ Smoke fire ( smoke_new kit ( v3 -0.4 0.0 -0.4 ) ( v3 0.8 0.8 0.8 ) 0.025 )
    ( smoke_burns fire )
    : i _q ( smoke_puff fire ( puff_fire ( v3 0.0 0.08 0.0 ) 0.15 0.08 ) )
    = good T
    = k 0
    ~ < k 8 { = good & good ( smoke_step fire / 1.0 24.0 ) = k + k 1 }
    : Volume v ( smoke_volume fire `fire` )
    : ~ f hot 0.0
    ~ x . v heat { = hot ( f_max hot # f x ) }
    ( say `the fire's hottest place (K)` hot )
    ( ok `a fire is as hot as a fire` & good & > hot 1000.0 < hot 2600.0 )
    = file ( fl_join work `/volume.f3d` )
    = good ( saved ( volume_save v ( string_data file ) ) )
    : ~ b same F
    ?? ( volume_load ( string_data file ) ) {
        T w → { = same & & == ( vec_len [f32] . w heat ) ( vec_len [f32] . v heat ) == . . w size y . . v size y == ( xxh64_slice ( gpu_bytes_f32 ( slice_from_vec [f32] . w density ) ) 0 ) ( xxh64_slice ( gpu_bytes_f32 ( slice_from_vec [f32] . v density ) ) 0 ) }
        F _e → {}
    }
    ( ok `a volume from its file` & good same )
    // a file cut short
    ?? ( read_file_bytes ( string_data file ) ) {
        T whole → {
            : b _t ( vec_truncate [u] whole / * 2 ( vec_len [u] whole ) 3 )
            ?? ( write_file_bytes ( string_data file ) whole ) { T _v → {} F _e → {} }
            ( ok `half a file is refused` ?? ( volume_load ( string_data file ) ) { T _v → F F _e → T } )
        }
        F _e → { ( ok `half a file is refused` F ) }
    }
}

// ── liquid ──

@ side_of ( HashMap i i ) sides i key → i { ^ ?? ( map_get [i i] sides key \ i x → i { ^ ( hash_mix x ) } \ i x i y → b { ^ == x y } ) { T v → v F → 0 } }

// Every side of a triangle once each way round.
@ closed Part p → b {
    : ( HashMap i i ) sides ( map_new [i i] )
    : i n ( part_vertices p )
    : ~ i k 0
    ~ < k ( vec_len [u32] . p idx ) {
        : i t * 3 / k 3
        : i a # i ( vec_at [u32] . p idx k )
        : i c # i ( vec_at [u32] . p idx + t % + k 1 3 )
        ? | >= a n >= c n { ^ F } {}
        : b fwd < a c
        : i key ? fwd + * a n c + * c n a
        : i was ( side_of sides key )
        : ?i _o ( map_set [i i] sides key + was ? fwd 1 -1 \ i x → i { ^ ( hash_mix x ) } \ i x i y → b { ^ == x y } )
        = k + k 1
    }
    = k 0
    ~ < k ( vec_len [u32] . p idx ) {
        : i t * 3 / k 3
        : i a # i ( vec_at [u32] . p idx k )
        : i c # i ( vec_at [u32] . p idx + t % + k 1 3 )
        ? != 0 ( side_of sides ? < a c + * a n c + * c n a ) { ^ F } {}
        = k + k 1
    }
    ^ > ( vec_len [u32] . p idx ) 0
}

@ volume_in Part p → f {
    : ~ f vol 0.0
    : ~ i q 0
    ~ < q ( part_triangles p ) {
        : V3 a ( at3 . p pos # i ( vec_at [u32] . p idx * 3 q ) )
        : V3 b ( at3 . p pos # i ( vec_at [u32] . p idx + * 3 q 1 ) )
        : V3 c ( at3 . p pos # i ( vec_at [u32] . p idx + * 3 q 2 ) )
        = vol + vol / ( v3_dot a ( v3_cross b c ) ) 6.0
        = q + q 1
    }
    ^ vol
}

@ dam GpuKit kit f cell → Liquid {
    : ~ Liquid l ( liquid_new kit ( v3_zero ) ( v3 0.8 0.4 0.1 ) cell 60000 )
    : ~ Obstacles pool ( obstacles_new )
    : i _b ( obstacles_box pool ( v3 0.05 0.1 0.2 ) ( aff_move ( v3 0.05 0.1 0.05 ) ) )
    : b _f ( liquid_fill l pool ( v3_zero ) )
    ^ l
}

@ liquids GpuKit kit s work → v {
    // a column twice as high as wide; T = t·√(2g/a) (Martin and Moyce 1952)
    : ~ Liquid l ( dam kit 0.0125 )
    : LiquidTotals t0 ( liquid_totals l )
    : ~ b good == . l n 8192
    : f unit ( float_sqrt / 0.1 19.62 )
    : ~ i k 0
    ~ < k 5 { = good & good ( liquid_step l * 0.5 unit ) = k + k 1 }
    : ( Vec f32 ) at ( liquid_points l )
    : ~ f far 0.0
    = k 0
    ~ < k . l n { = far ( f_max far # f ( vec_at [f32] at * 3 k ) ) = k + k 1 }
    ( say `the dam's front at T 2.5 (2.98 measured)` / far 0.1 )
    : LiquidTotals t1 ( liquid_totals l )
    : f e0 + . t0 kinetic . t0 potential
    : f e1 + . t1 kinetic . t1 potential
    ( say `energy left` / e1 e0 )
    ( ok `a dam breaks` & & good ( near / far 0.1 3.2 0.5 ) & > / e1 e0 0.85 < / e1 e0 1.01 )
    // its skin
    : Part skin ( liquid_surface l 2 )
    ( say `volume inside the skin over the particles'` / ( volume_in skin ) . t1 volume )
    ( ok `the skin is closed` ( closed skin ) )
    ( ok `and holds what the particles are` ( near / ( volume_in skin ) . t1 volume 1.0 0.12 ) )
    // it comes to rest, level
    = k 0
    ~ < k 60 { = good & good ( liquid_step l / 1.0 12.0 ) = k + k 1 }
    : LiquidTotals t2 ( liquid_totals l )
    : f level / . t2 volume * 0.8 0.1
    ( say `height at rest over the level's` / / * 2.0 . t2 potential * * 1000.0 . t2 volume 9.81 level )
    ( say `speed at rest (m/s)` ( float_sqrt / . t2 kinetic * 500.0 . t2 volume ) )
    ( ok `it comes to rest, none lost` & & good == . l n 8192 & ( near / / * 2.0 . t2 potential * * 1000.0 . t2 volume 9.81 level 1.0 0.12 ) < . t2 kinetic * 0.02 . t0 potential )
    // twice, and from a file
    : ~ Liquid a ( dam kit 0.0125 )
    : ~ Liquid b0 ( dam kit 0.0125 )
    : ~ Liquid c ( dam kit 0.0125 )
    = k 0
    ~ < k 4 { = good & & good ( liquid_step a 0.03 ) ( liquid_step b0 0.03 ) = k + k 1 }
    : String file ( fl_join work `/liquid.f3d` )
    = good & & good ( saved ( liquid_save b0 ( string_data file ) ) ) ( saved ( liquid_load c ( string_data file ) ) )
    ~ < k 8 { = good & & & good ( liquid_step a 0.03 ) ( liquid_step b0 0.03 ) ( liquid_step c 0.03 ) = k + k 1 }
    : i h ( bits_of kit . a a * 4 . a n )
    ( ok `the same liquid twice, bit for bit` & good == h ( bits_of kit . b0 a * 4 . b0 n ) )
    ( ok `and from a file half way` == h ( bits_of kit . c a * 4 . c n ) )
}

// A mesh that lies in the water and a box that sweeps through it: none of it gets inside.
@ stirred GpuKit kit → v {
    : ~ Liquid l ( liquid_new kit ( v3_zero ) ( v3 0.8 0.4 0.4 ) 0.025 40000 )
    : ~ Obstacles pool ( obstacles_new )
    : i _b ( obstacles_box pool ( v3 1.0 0.1 1.0 ) ( aff_move ( v3 0.0 0.1 0.0 ) ) )
    : ~ Obstacles o ( obstacles_new )
    : Aff at ( aff_trs ( v3 0.6 0.1 0.2 ) ( quat_axis ( v3 0.0 1.0 0.0 ) 0.6 ) ( v3_all 1.0 ) )
    : i _m ( obstacles_mesh o ( shape_box ( v3 0.12 0.12 0.12 ) ) 0.01 at )
    : V3 half ( v3 0.03 0.15 0.12 )
    : i oar ( obstacles_box o half ( aff_move ( v3 0.1 0.15 0.2 ) ) )
    : ~ b good & ( liquid_obstacles l o ) ( liquid_fill l pool ( v3_zero ) )
    : i n . l n
    : f dt / 1.0 24.0
    : ~ f x 0.1
    : ~ i k 0
    ~ < k 14 {
        = x + x 0.02
        ( obstacles_move o oar ( aff_move ( v3 x 0.15 0.2 ) ) dt )
        = good & & good ( liquid_obstacles l o ) ( liquid_step l dt )
        = k + k 1
    }
    : ( Vec f32 ) pts ( liquid_points l )
    : Aff back ?? ( aff_inverse at ) { T m → m F → ( aff_one ) }
    : ~ f deep 0.0
    = k 0
    ~ < k . l n {
        : V3 p ( at3 pts k )
        : V3 a ( aff_point back p )
        : V3 q ( v3_sub p ( v3 x 0.15 0.2 ) )
        : f in1 ( f_min - 0.06 ( float_abs . a x ) ( f_min - 0.06 ( float_abs . a y ) - 0.06 ( float_abs . a z ) ) )
        : f in2 ( f_min - . half x ( float_abs . q x ) ( f_min - . half y ( float_abs . q y ) - . half z ( float_abs . q z ) ) )
        = deep ( f_max deep ( f_max in1 in2 ) )
        = k + k 1
    }
    ( say `deepest inside a solid (cells)` / deep 0.025 )
    ( say `speed the oar gives (m/s), itself 0.48` ( liquid_speed l ) )
    ( ok `water goes round a mesh and a moving box` & & good == n . l n & < deep 0.0125 > ( liquid_speed l ) 0.3 )
}

// Rain on a slope, a spout, foam: nothing goes through the ground.
@ slopes GpuKit kit s work → v {
    : ~ Ground g ( ground_new `slope` 17 17 0.05 )
    : ~ i k 0
    ~ < k 289 { ( vec_put [f32] . g height k # f32 + 0.06 * 0.012 # f % k 17 ) = k + k 1 }
    : ~ Obstacles o ( obstacles_new )
    ( obstacles_land o g )
    : ~ Liquid l ( liquid_new kit ( v3 -0.4 0.0 -0.2 ) ( v3 0.8 0.8 0.4 ) 0.025 40000 )
    : ~ Obstacles jet ( obstacles_new )
    : i _b ( obstacles_ball jet ( v3 0.2 0.6 0.0 ) 0.07 )
    : ~ b good ( liquid_obstacles l o )
    : i _s ( liquid_spout l jet ( v3 0.0 -2.0 0.0 ) )
    : ~ Foam fo ( foam_new kit 20000 )
    ~ < k 301 { = good & & good ( liquid_step l / 1.0 24.0 ) ( foam_step fo l / 1.0 24.0 ) = k + k 1 }
    : ( Vec f32 ) at ( liquid_points l )
    : ~ f under 0.0
    = k 0
    ~ < k . l n { : V3 p ( at3 at k ) = under ( f_max under - ( ground_at g . p x . p z ) . p y ) = k + k 1 }
    ( say `poured particles` # f . l n )
    ( say `foam` # f . fo born )
    ( say `deepest under the ground (m)` under )
    ( ok `a spout fills a slope` & & good > . l n 1000 < under 0.005 )
    // drops fall at their speed, flakes lie on the ground
    : V3 from ( v3 -0.4 0.0 -0.4 )
    : ~ Drift rain ( drift_rain kit 2000 from ( v3 0.8 30.0 0.8 ) )
    = . rain swirl 0.0
    = . rain gust 0.0
    = . rain small 0.001
    = . rain large 0.001
    = k 0
    = good T
    ~ < k 72 { = good & good ( drift_step rain / 1.0 24.0 ) = k + k 1 }
    : ( Vec f32 ) v ( drift_velocities rain )
    : ~ f sum 0.0
    : ~ f many 0.0
    = k 0
    ~ < k 2000 { ? > # f ( vec_at [f32] v + * 4 k 3 ) 2.5 { = sum + sum # f ( vec_at [f32] v + * 4 k 1 ) = many + many 1.0 } {} = k + k 1 }
    ( say `drops fall at (m/s)` / sum many )
    ( ok `rain falls as fast as it is to` & good ( near / sum many -7.5 0.1 ) )
    : ~ Drift snow ( drift_snow kit 3000 from ( v3 0.8 1.0 0.8 ) )
    : ~ Drift snow2 ( drift_snow kit 3000 from ( v3 0.8 1.0 0.8 ) )
    : ~ Drift snow3 ( drift_snow kit 3000 from ( v3 0.8 1.0 0.8 ) )
    = . snow wind ( v3 1.5 0.0 0.0 )
    = . snow2 wind ( v3 1.5 0.0 0.0 )
    = . snow3 wind ( v3 1.5 0.0 0.0 )
    = good & & ( drift_obstacles snow o ) ( drift_obstacles snow2 o ) ( drift_obstacles snow3 o )
    = k 0
    ~ < k 30 { = good & & good ( drift_step snow / 1.0 24.0 ) ( drift_step snow2 / 1.0 24.0 ) = k + k 1 }
    : String file ( fl_join work `/snow.f3d` )
    = good & & good ( saved ( drift_save snow2 ( string_data file ) ) ) ( saved ( drift_load snow3 ( string_data file ) ) )
    ~ < k 48 { = good & & & good ( drift_step snow / 1.0 24.0 ) ( drift_step snow2 / 1.0 24.0 ) ( drift_step snow3 / 1.0 24.0 ) = k + k 1 }
    : ( Vec f32 ) pl ( drift_places snow )
    : ( Vec f32 ) vl ( drift_velocities snow )
    : ~ i lie 0
    = under 0.0
    = k 0
    ~ < k 3000 { : V3 p ( at4 pl k ) = under ( f_max under - ( ground_at g . p x . p z ) . p y ) ? < # f ( vec_at [f32] vl + * 4 k 3 ) -0.5 { = lie + lie 1 } {} = k + k 1 }
    ( say `flakes that lie` # f lie )
    ( ok `snow settles on the ground, not under it` & & good > lie 100 < under 0.004 )
    ( ok `the same snow twice` == ( bits_of kit . snow a 12000 ) ( bits_of kit . snow2 a 12000 ) )
    ( ok `and from a file half way` == ( bits_of kit . snow a 12000 ) ( bits_of kit . snow3 a 12000 ) )
    ( ok `flakes as instances` == 3000 ( scatter_len ( drift_scatter snow 0 0.02 0.0 1.0e9 ) ) )
}

// How uneven n flakes lie in their box: the most that one of ten layers has too many or
// too few, along each axis, as a share of what it should have; 9 where one is outside.
@ uneven Drift d → f {
    : ( Vec f32 ) p ( drift_places d )
    : ( Vec i ) has ( vec_zeroed [i] 30 )
    : ~ i k 0
    ~ < k . d n {
        : V3 q ( v3_sub ( at4 p k ) . d from )
        : ~ i a 0
        ~ < a 3 {
            : f t ? == a 0 / . q x . . d size x ? == a 1 / . q y . . d size y / . q z . . d size z
            ? & > t -0.02 < t 1.02 {} { ^ 9.0 }
            : i at + * 10 a # i ( f_clamp * 10.0 t 0.0 9.0 )
            ( vec_put [i] has at + 1 ( vec_at [i] has at ) )
            = a + a 1
        }
        = k + k 1
    }
    : f each * 0.1 # f . d n
    : ~ f worst 0.0
    ~ x has { = worst ( f_max worst / ( float_abs - # f x each ) each ) }
    ^ worst
}

@ boxes_that_go GpuKit kit → v {
    : ~ b good T
    : ~ f worst 0.0
    : ~ i way 0
    ~ < way 5 {
        : V3 v ? == way 0 ( v3 0.0 -3.0 0.0 ) ? == way 1 ( v3 0.0 3.0 0.0 ) ? == way 2 ( v3 6.0 0.0 -4.0 ) ? == way 3 ( v3 2.0 -9.0 1.0 ) ( v3_zero )
        : ~ Drift d ( drift_snow kit 8000 ( v3 -4.0 20.0 -4.0 ) ( v3 8.0 8.0 8.0 ) )
        : ~ Drift e ( drift_snow kit 8000 ( v3 -4.0 20.0 -4.0 ) ( v3 8.0 8.0 8.0 ) )
        : ~ i k 0
        ~ < k 72 {
            // (and once a jump: by more than the box, up or down or along, and by half of it)
            : V3 jump ? != k 40 ( v3_zero ) ? == way 0 ( v3 0.0 20.0 0.0 ) ? == way 1 ( v3 0.0 -20.0 0.0 ) ? == way 2 ( v3 30.0 0.0 0.0 ) ( v3 0.0 4.0 0.0 )
            = . d from ( v3_add ( v3_mad . d from v / 1.0 24.0 ) jump )
            = . e from . d from
            = good & & good ( drift_step d / 1.0 24.0 ) ( drift_step e / 1.0 24.0 )
            ? | == k 40 == k 71 { = worst ( f_max worst ( uneven d ) ) } {}
            = k + k 1
        }
        = good & good == ( bits_of kit . d a 32000 ) ( bits_of kit . e a 32000 )
        = way + way 1
    }
    ( say `a tenth of a box of snow that goes has too many or too few, share` worst )
    ( ok `flakes stay even however their box goes, and the same twice` & good < worst 0.35 )
    // what lies where the box no longer is comes back into the air
    : ~ Obstacles o ( obstacles_new )
    : i _b ( obstacles_box o ( v3 100.0 1.0 100.0 ) ( aff_move ( v3 0.0 -1.0 0.0 ) ) )
    : ~ Drift d ( drift_snow kit 8000 ( v3 -4.0 0.0 -4.0 ) ( v3 8.0 2.0 8.0 ) )
    = good ( drift_obstacles d o )
    : ~ i k 0
    ~ < k 60 { = good & good ( drift_step d / 1.0 24.0 ) = k + k 1 }
    = . d from ( v3 40.0 0.0 0.0 )
    = good & good ( drift_step d / 1.0 24.0 )
    ( say `and where it left what lay on the ground` ( uneven d ) )
    ( ok `none is left behind on the ground` & good < ( uneven d ) 0.35 )
}

// ── what cannot be ──

@ hash_f32s ( Vec f32 ) v → i { ^ ( xxh64_slice ( gpu_bytes_f32 ( slice_from_vec [f32] v ) ) 0 ) }

@ same_list ( Vec f32 ) a ( Vec f32 ) b → b { ^ & == ( vec_len [f32] a ) ( vec_len [f32] b ) == ( hash_f32s a ) ( hash_f32s b ) }

@ list_of i n f from → ( Vec f32 ) { : ( Vec f32 ) v ( vec_new [f32] ) : ~ i k 0 ~ < k n { ( vec_push [f32] v # f32 + from * 0.37 # f k ) = k + k 1 } ^ v }

@ state_in GpuKit kit i kind s path → b {
    ? == kind 2 { : ~ Smoke x ( smoke_new kit ( v3_zero ) ( v3_all 1.0 ) 0.0625 ) ^ ( took ( smoke_load x path ) ) } {}
    ? == kind 3 { : ~ Liquid x ( liquid_new kit ( v3_zero ) ( v3_all 1.0 ) 0.125 100 ) ^ ( took ( liquid_load x path ) ) } {}
    ? == kind 4 { : ~ Foam x ( foam_new kit 100 ) ^ ( took ( foam_load x path ) ) } {}
    : ~ Drift x ( drift_snow kit 100 ( v3_zero ) ( v3_all 1.0 ) )
    ^ ( took ( drift_load x path ) )
}

@ frames GpuKit kit s work → v {
    : String file ( fl_join work `/whole.f3d` )
    : s path ( string_data file )
    : ~ Scatter s ( scatter_new `Löwenzahn` 7 )
    = . s parent 3
    = . s at ( list_of 36 0.1 )
    = . s give 0.123456789
    = . s root ( list_of 3 5.0 )
    = . s moves T
    : ~ b good ( saved ( scatter_save s path ) )
    ?? ( scatter_load path ) {
        T t → { = good & & & good & == . t mesh 7 == . t parent 3 & == . t give . s give . t moves & & ( same_list . s at . t at ) ( same_list . s root . t root ) != 0 ( nurl_str_eq ( string_data . t name ) `Löwenzahn` ) }
        F e → { ( nurl_println ( string_data e ) ) = good F }
    }
    ( ok `a scatter from its file, all of it` good )
    // one as it was written before `give` and `moves`
    : ~ Crate old ( crate_new )
    : ( Vec f ) n ( vec_new [f] )
    ( vec_push [f] n 7.0 ) ( vec_push [f] n 3.0 )
    ( crate_put_numbers old `scatter` n )
    ( crate_put old `at` ( list_of 36 0.1 ) )
    = good ( saved ( crate_save old path ) )
    ( ok `one without them is refused, and why` & good ?? ( scatter_load path ) { T _t → F F e → ( string_contains e `another version` ) } )
    : ~ Part p ( part_new 5 )
    = . p pos ( list_of 9 0.0 )
    = . p tan ( list_of 12 1.0 )
    = . p uv1 ( list_of 6 2.0 )
    = . p weights ( list_of 12 3.0 )
    ~ < ( vec_len [i32] . p joints ) 12 { ( vec_push [i32] . p joints # i32 - ( vec_len [i32] . p joints ) 2 ) }
    ( vec_push [u32] . p idx # u32 0 ) ( vec_push [u32] . p idx # u32 2 ) ( vec_push [u32] . p idx # u32 1 )
    ( vec_push [Morph] . p morphs @ Morph { ( string_from `smile` ) ( list_of 9 4.0 ) ( vec_new [f32] ) } )
    = good ( saved ( part_save p path ) )
    ?? ( part_load path ) {
        T q → {
            = good & & & & good == . q material 5 & ( same_list . p pos . q pos ) ( same_list . p tan . q tan ) & ( same_list . p uv1 . q uv1 ) ( same_list . p weights . q weights ) & == 3 ( vec_len [u32] . q idx ) == 1 ( vec_len [Morph] . q morphs )
            : ~ i k 0
            ~ < k 12 { = good & good == - k 2 # i ( vec_at [i32] . q joints k ) = k + k 1 }
            ? good { : Morph m ( mem_dup ( vec_at [Morph] . q morphs 0 ) ) = good & ( same_list . m pos ( list_of 9 4.0 ) ) != 0 ( nurl_str_eq ( string_data . m name ) `smile` ) } {}
        }
        F e → { ( nurl_println ( string_data e ) ) = good F }
    }
    ( ok `a mesh from its file, all of it` good )
    // sizes that are no numbers, that are too large, and that are not what is there
    : ~ i k 0
    : ~ i let_in 0
    ~ < k 4 {
        : f bad ? == k 0 / 0.0 0.0 ? == k 1 / 1.0 0.0 ? == k 2 1.0e300 3.0
        : ~ Crate c ( crate_new )
        : ( Vec f ) m ( vec_new [f] )
        ~ < ( vec_len [f] m ) 14 { ( vec_push [f] m ? == k 3 bad ? == ( vec_len [f] m ) 1 bad 2.0 ) }
        ( crate_put_numbers c `volume` m )
        ( crate_put c `density` ( list_of 8 0.0 ) )
        ( crate_put_numbers c `scatter` m ) ( crate_put_numbers c `part` m ) ( crate_put_numbers c `smoke` m ) ( crate_put_numbers c `liquid` m ) ( crate_put_numbers c `foam` m ) ( crate_put_numbers c `drift` m )
        ? ( saved ( crate_save c path ) ) {} { = let_in + let_in 1 }
        ?? ( volume_load path ) { T _v → { = let_in + let_in 1 } F _e → {} }
        // the same for each of the others, with as many numbers as it has
        : ~ i kind 0
        ~ < kind 6 {
            : s name ?? kind { 0 → `scatter` 1 → `part` 2 → `smoke` 3 → `liquid` 4 → `foam` _ → `drift` }
            : i many ?? kind { 0 → 4 1 → 2 2 → 9 3 → 6 4 → 6 _ → 7 }
            : ~ Crate g ( crate_new )
            : ( Vec f ) q ( vec_new [f] )
            ~ < ( vec_len [f] q ) many { ( vec_push [f] q ? == k 3 -5.0 ? == ( vec_len [f] q ) 1 bad 2.0 ) }
            ( crate_put_numbers g name q )
            ( crate_put g `at` ( list_of 5 0.0 ) )
            ( crate_put g `idx` ( list_of 3 1.0 ) )
            ? ( saved ( crate_save g path ) ) {} { = let_in + let_in 1 }
            : b in ?? kind {
                0 → ?? ( scatter_load path ) { T _v → T F _e → F }
                1 → ?? ( part_load path ) { T _v → T F _e → F }
                _ → ( state_in kit kind path )
            }
            ? in { ( nurl_println name ) = let_in + let_in 1 } {}
            = kind + kind 1
        }
        = k + k 1
    }
    ( ok `files with sizes that cannot be are refused` == let_in 0 )
}

@ took ! v String r → b { ^ ?? r { T _v → T F _e → F } }

// Sizes, numbers and times that cannot be: no room, no step, and nothing that stops.
@ refusals GpuKit kit → v {
    : f nan / 0.0 0.0
    : f inf / 1.0 0.0
    : V3 one ( v3_all 1.0 )
    : ~ i wrong 0
    : ~ i k 0
    ~ < k 8 {
        : f cell ?? k { 0 → 0.0 1 → nan 2 → 1.0e-9 3 → -0.1 4 → inf 5 → 1.0e-320 _ → 0.0625 }
        : V3 size ?? k { 6 → ( v3 1.0 nan 1.0 ) 7 → ( v3 1.0 1.0 1.0e30 ) _ → one }
        : ~ Smoke s ( smoke_new kit ( v3_zero ) size cell )
        : i _p ( smoke_puff s ( puff_new ( v3_all 0.5 ) 0.2 ) )
        ? | | ( smoke_ok s ) ( smoke_step s 0.04 ) ( smoke_once s 0.04 ) { = wrong + wrong 1 } {}
        ? > ( vec_len [f32] . ( smoke_volume s `none` ) density ) 0 { = wrong + wrong 1 } {}
        : ~ Liquid l ( liquid_new kit ( v3_zero ) size cell 1000 )
        : ~ Obstacles pool ( obstacles_new )
        : i _b ( obstacles_ball pool ( v3_all 0.5 ) 0.3 )
        ? | | ( liquid_ok l ) ( liquid_fill l pool ( v3_zero ) ) ( liquid_step l 0.04 ) { = wrong + wrong 1 } {}
        ? > ( part_vertices ( liquid_surface l 2 ) ) 0 { = wrong + wrong 1 } {}
        = k + k 1
    }
    ( ok `no box of cells of nothing, or of too many` == wrong 0 )
    = wrong 0
    = k 0
    ~ < k 3 {
        : i many ?? k { 0 → -5 1 → 4611686018427387904 _ → 9000000000000000000 }
        : ~ Foam fo ( foam_new kit many )
        : ~ Drift d ( drift_snow kit many ( v3_zero ) one )
        : ~ Liquid l ( liquid_new kit ( v3_zero ) one 0.125 many )
        ? | | | ( foam_ok fo ) ( foam_step fo l 0.04 ) | ( drift_ok d ) ( drift_step d 0.04 ) | ( liquid_ok l ) ( liquid_step l 0.04 ) { = wrong + wrong 1 } {}
        = k + k 1
    }
    ( ok `nor so many particles` == wrong 0 )
    // times, and settings under which a step has no length
    = wrong 0
    : ~ Smoke s ( smoke_new kit ( v3_zero ) one 0.0625 )
    : i _p ( smoke_puff s ( puff_new ( v3_all 0.5 ) 0.2 ) )
    : ~ Liquid l ( liquid_new kit ( v3_zero ) one 0.125 1000 )
    : ~ Drift d ( drift_snow kit 100 ( v3_zero ) one )
    = k 0
    ~ < k 2 {
        : f dt ? == k 0 nan inf
        ? | | | ( smoke_step s dt ) ( smoke_once s dt ) | ( liquid_step l dt ) ( liquid_once l dt ) | ( drift_step d dt ) ( drift_step_in d s dt ) { = wrong + wrong 1 } {}
        = k + k 1
    }
    ? & & ( smoke_step s 0.04 ) ( liquid_step l 0.04 ) ( drift_step d 0.04 ) {} { = wrong + wrong 1 }
    : i nx . s nx
    ? | ( smoke_room s 0 16 16 ) ( smoke_room s 2097152 2097152 16 ) { = wrong + wrong 1 } {}
    // a room without an end, and margins that are none
    ? & ( smoke_fit s nan @ Box3 { ( v3_all - 0.0 inf ) ( v3_all inf ) } ) ( smoke_fit s 0.1 @ Box3 { ( v3_all nan ) ( v3_all 1.0e300 ) } ) {} { = wrong + wrong 1 }
    ? | > . s nx 64 ! ( smoke_step s 0.04 ) { = wrong + wrong 1 } {}
    = . s cfl 0.0
    = . l cfl 0.0
    ? | ( smoke_step s 0.04 ) ( liquid_step l 0.04 ) { = wrong + wrong 1 } {}
    ? > ( part_vertices ( liquid_surface l 0 ) ) 0 { = wrong + wrong 1 } {}
    ( ok `nor a step of a time that is none` == wrong 0 )
    // meshes whose distances cannot be known
    = wrong 0
    : ~ Obstacles o ( obstacles_new )
    : Part ball ( shape_sphere 1.0 8 )
    : ~ Part torn ( shape_sphere 1.0 8 )
    ( vec_put [f32] . torn pos 4 # f32 nan )
    : ~ Part short ( shape_sphere 1.0 8 )
    ( vec_put [u32] . short idx 0 # u32 1000000 )
    ? & & == -1 ( obstacles_mesh o ball 0.0 ( aff_one ) ) == -1 ( obstacles_mesh o ball nan ( aff_one ) ) == -1 ( obstacles_mesh o ball 1.0e-6 ( aff_one ) ) {} { = wrong + wrong 1 }
    ? & & == -1 ( obstacles_mesh o torn 0.1 ( aff_one ) ) == -1 ( obstacles_mesh o short 0.1 ( aff_one ) ) == 0 ( obstacles_mesh o ball 0.1 ( aff_one ) ) {} { = wrong + wrong 1 }
    ( ok `nor an obstacle of what is no mesh` == wrong 0 )
}

@ main → i {
    : GpuKit kit ( gk_open_best )
    ? ( gk_ok kit ) {} { ( nurl_println `no device and no C++ compiler: skipped` ) ^ 77 }
    ( nurl_print `on ` )
    ( nurl_println ( gk_backend kit ) )
    : s work ? > ( nurl_argv_count ) 1 ( nurl_argv_get 1 ) `/tmp`
    ( orders kit )
    ( solids kit )
    ( vortex kit )
    ( smokes kit work )
    ( liquids kit work )
    ( stirred kit )
    ( slopes kit work )
    ( boxes_that_go kit )
    ( frames kit work )
    ( refusals kit )
    ( nurl_println ? == g_fail 0 `fluid3d: all passed` `fluid3d: FAILURES` )
    ^ ? == g_fail 0 0 1
}
