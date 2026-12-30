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
    ( nurl_println ? == g_fail 0 `fluid3d: all passed` `fluid3d: FAILURES` )
    ^ ? == g_fail 0 0 1
}
