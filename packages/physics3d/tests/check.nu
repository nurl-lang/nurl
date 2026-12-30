// tests/check.nu — bodies fall, slide, bounce, stack, turn and hang as they
// should, nothing goes through anything, and every thread count gives the same
// bits.
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `deps/vmath/src/noise.nu`
$ `src/physics3d.nu`

: ~ i g_fail 0

@ ok s what b good f x → v {
    ? good { ( nurl_print `ok   ` ) } { ( nurl_print `FAIL ` ) = g_fail + g_fail 1 }
    ( nurl_print what )
    ( nurl_print `  ` )
    ( nurl_println ( nurl_str_float x ) )
}

@ near f a f b f eps → b { ^ < ( float_abs - a b ) eps }

@ must ! i String r → i {
    ?? r {
        T h → { ^ h }
        F e → { ( nurl_print `FAIL refused: ` ) ( nurl_println ( string_data e ) ) = g_fail + g_fail 1 ^ -1 }
    }
}

@ refused s what ! i String r → v {
    : ~ b no F
    ?? r { T _ → {} F e → { = no > ( string_len e ) 10 } }
    ( ok what no 0.0 )
}

: f DT 0.016666666666666666

@ run inout Physics w i n → v { : ~ i k 0 ~ < k n { ( phys_step w DT ) = k + k 1 } }

@ awake → PhysicsOpts { : ~ PhysicsOpts o ( phys_opts ) = . o still_for 0.0 ^ o }

@ floating → PhysicsOpts { : ~ PhysicsOpts o ( awake ) = . o gravity ( v3_zero ) ^ o }

@ stuff f mu f e → Matter { ^ ( matter 500.0 mu e ) }

@ ground Physics w f mu f e → i { ^ ( must ( phys_put w ( body_spec STATIC ( v3 0.0 -0.5 0.0 ) ) ( solid_box ( v3 100.0 0.5 100.0 ) ) ( stuff mu e ) ) ) }

@ put Physics w V3 at Solid fo Matter m → i { ^ ( must ( phys_put w ( body_spec DYNAMIC at ) fo m ) ) }

@ y_of Physics w i b → f { ^ . . ( body_pose w b ) p y }

// ── geometry ──

@ hulls → v {
    : Physics w ( phys_new ( phys_opts ) )
    : ( Vec V3 ) p ( vec_new [V3] )
    : ~ i k 0
    ~ < k 8 { ( vec_push [V3] p ( v3 ? == & k 1 0 -1.0 1.0 ? == & k 2 0 -0.5 0.5 ? == & k 4 0 -0.25 0.25 ) ) = k + k 1 }
    ~ < k 500 { ( vec_push [V3] p ( v3 ( rand_between 1 * 3 k -1.0 1.0 ) ( rand_between 1 + 1 * 3 k -0.5 0.5 ) ? == & k 1 0 0.25 -0.25 ) ) = k + k 1 }
    ?? ( hull_of p 128 ) {
        T h → {
            : Bulk b ( hull_bulk h )
            ( ok `hull of a box and 492 points in it: 8 corners, 6 faces` & == 8 ( vec_len [V3] . h verts ) == 6 ( vec_len [V3] . h normals ) # f ( vec_len [i] . h loops ) )
            ( ok `  its volume and inertia` & ( near . b volume 1.0 1.0e-12 ) ( near . . b inertia xx / + 0.25 0.0625 3.0 1.0e-12 ) . b volume )
        }
        F e → ( ok ( string_data e ) F 0.0 )
    }
    ( vec_clear [V3] p )
    = k 0
    ~ < k 3000 { ( vec_push [V3] p ( v3_unit ( v3 ( rand_between 2 * 3 k -1.0 1.0 ) ( rand_between 2 + 1 * 3 k -1.0 1.0 ) ( rand_between 2 + 2 * 3 k -1.0 1.0 ) ) ) ) = k + k 1 }
    ?? ( hull_of p 128 ) {
        T h → {
            // Euler: corners - edges + faces = 2, and every corner inside of every face
            : i e / ( vec_len [i] . h loops ) 2
            ( ok `hull of 3000 points on a ball: closed` == 2 + - ( vec_len [V3] . h verts ) e ( vec_len [V3] . h normals ) # f ( vec_len [V3] . h verts ) )
            : ~ f out -1.0e300
            ~ q . h verts {
                = k 0
                ~ < k ( vec_len [V3] . h normals ) { = out ( f_max out - ( v3_dot q ( vec_at [V3] . h normals k ) ) ( vec_at [f] . h offsets k ) ) = k + k 1 }
            }
            ( ok `  and convex` < out 1.0e-5 out )
        }
        F e → ( ok ( string_data e ) F 0.0 )
    }
    ( vec_clear [V3] p )
    = k 0
    ~ < k 30 { ( vec_push [V3] p ( v3 ( rand_between 3 * 2 k -1.0 1.0 ) ( rand_between 3 + 1 * 2 k -1.0 1.0 ) 0.5 ) ) = k + k 1 }
    ( refused `points in a plane are no hull` ( phys_hull w p ) )
    ( vec_clear [V3] p )
    = k 0
    ~ < k 30 { ( vec_push [V3] p ( v3 # f k # f * 2 k 0.0 ) ) = k + k 1 }
    ( refused `points on a line are no hull` ( phys_hull w p ) )
    ( vec_push [V3] p ( v3 0.0 / 0.0 0.0 0.0 ) )
    ( refused `a point that is no number` ( phys_hull w p ) )
}

@ refusals → v {
    : Physics w ( phys_new ( phys_opts ) )
    : f nan / 0.0 0.0
    : Matter m ( stuff 0.5 0.0 )
    ( refused `a box without height` ( phys_put w ( body_spec DYNAMIC ( v3_zero ) ) ( solid_box ( v3 1.0 0.0 1.0 ) ) m ) )
    ( refused `a ball without a number` ( phys_put w ( body_spec DYNAMIC ( v3_zero ) ) ( solid_ball nan ) m ) )
    ( refused `a body nowhere` ( phys_put w ( body_spec DYNAMIC ( v3 nan 0.0 0.0 ) ) ( solid_ball 1.0 ) m ) )
    ( refused `a body far beyond` ( phys_put w ( body_spec DYNAMIC ( v3 1.0e30 0.0 0.0 ) ) ( solid_ball 1.0 ) m ) )
    ( refused `a negative density` ( phys_put w ( body_spec DYNAMIC ( v3_zero ) ) ( solid_ball 1.0 ) ( matter -1.0 0.5 0.0 ) ) )
    ( refused `a hull that is not there` ( phys_put w ( body_spec DYNAMIC ( v3_zero ) ) ( solid_hull 7 ) m ) )
    ( ok `  and nothing of them stays` == 0 . ( phys_state w ) bodies 0.0 )
    : i a ( put w ( v3_zero ) ( solid_ball 1.0 ) m )
    ( refused `a joint of one body` ( joint_ball w a a ( v3_zero ) ) )
    ( ok `numbers that are none change nothing` ! | ( body_kick w a ( v3 nan 0.0 0.0 ) ( v3_zero ) ) ( body_set_speed w a ( v3 0.0 nan 0.0 ) ( v3_zero ) ) 0.0 )
    ( body_remove w a )
    ( body_remove w a )
    ( ok `a handle of a body that is gone is nothing` & == 0.0 ( body_mass w a ) ! ( body_wake_ok w a ) 0.0 )
}

@ body_wake_ok Physics w i a → b { ( body_wake w a ) ^ ( body_kick w a ( v3 1.0 0.0 0.0 ) ( v3_zero ) ) }

// ── one body ──

@ flight → v {
    : ~ Physics w ( phys_new ( awake ) )
    : ~ BodySpec s ( body_spec DYNAMIC ( v3 0.0 100.0 0.0 ) )
    = . s speed ( v3 10.0 20.0 0.0 )
    : i a ( must ( phys_put w s ( solid_ball 0.5 ) ( stuff 0.5 0.0 ) ) )
    ( run w 180 )
    : V3 p . ( body_pose w a ) p
    ( ok `a thrown ball is on its parabola after 3 s, m off` < ( v3_dist p ( v3 30.0 - 160.0 * 4.905 9.0 0.0 ) ) 1.0e-9 ( v3_dist p ( v3 30.0 - 160.0 * 4.905 9.0 0.0 ) ) )
}

@ tumbling → v {
    : ~ Physics w ( phys_new ( floating ) )
    : ~ BodySpec s ( body_spec DYNAMIC ( v3_zero ) )
    = . s spin ( v3 0.01 10.0 0.02 )
    : i a ( must ( phys_put w s ( solid_box ( v3 0.1 0.3 0.5 ) ) ( stuff 0.5 0.0 ) ) )
    : PhysicsSums e0 ( phys_sums w )
    : ~ f de 0.0
    : ~ f dl 0.0
    : ~ i flips 0
    : ~ f sign 1.0
    : ~ i k 0
    ~ < k 3600 {
        ( phys_step w DT )
        : PhysicsSums e ( phys_sums w )
        = de ( f_max de ( float_abs - / . e kinetic . e0 kinetic 1.0 ) )
        = dl ( f_max dl / ( v3_dist . e turning . e0 turning ) ( v3_len . e0 turning ) )
        : V3 u ( quat_turned . ( body_pose w a ) q ( v3 0.0 1.0 0.0 ) )
        ? < * . u y sign -0.8 { = sign - 0.0 sign = flips + flips 1 } {}
        = k + k 1
    }
    ( ok `a body spun about its middle axis turns over, again and again` & > flips 10 < flips 40 # f flips )
    ( ok `  its energy in 60 s, share lost or won` < de 2.0e-4 de )
    ( ok `  its angular momentum` < dl 1.0e-10 dl )
}

@ slides Solid fo f mu f deg f high → f {
    : ~ PhysicsOpts o ( awake )
    : V2 cs ( cos_sin * deg 0.017453292519943295 )
    = . o gravity ( v3 * 9.81 . cs y * -9.81 . cs x 0.0 )
    : ~ Physics w ( phys_new o )
    : i g ( ground w mu 0.0 )
    : i a ( put w ( v3 0.0 high 0.0 ) fo ( stuff mu 0.0 ) )
    ( run w 60 )
    : f x0 . . ( body_pose w a ) p x
    ( run w 90 )
    ^ - . . ( body_pose w a ) p x x0
}

@ slope s what Solid fo f mu f exact f high → v {
    : ~ f lo 0.0
    : ~ f hi 60.0
    : ~ i k 0
    ~ < k 12 {
        : f m * 0.5 + lo hi
        ? > ( slides fo mu m high ) 0.01 { = hi m } { = lo m }
        = k + k 1
    }
    ( ok what < ( float_abs - / hi exact 1.0 ) 0.01 hi )
}

@ friction → v {
    ( slope `a box with friction 0.5 starts to slide at 26.565°` ( solid_box ( v3_all 0.5 ) ) 0.5 26.565 0.5 )
    ( slope `…with 0.3 at 16.699°` ( solid_box ( v3 0.5 0.2 0.4 ) ) 0.3 16.699 0.2 )
    ( slope `a cylinder on its end with 0.5` ( solid_cylinder 0.8 0.5 ) 0.5 26.565 0.5 )
    // sliding: a = g (sin - mu cos)
    : f d ( slides ( solid_box ( v3_all 0.5 ) ) 0.3 30.0 0.5 )
    : f a * 9.81 - 0.5 * 0.3 0.8660254037844387
    ( ok `  how far it slides in the second to the 2.5th second` < ( float_abs - / d * * 0.5 a - 6.25 1.0 1.0 ) 0.01 d )
    // a ball rolls down with 5/7 of that without friction
    : f r ( slides ( solid_ball 0.5 ) 0.8 20.0 0.5 )
    : f b * * 9.81 0.3420201433256687 / 5.0 7.0
    ( ok `a ball rolls down a slope of 20°` < ( float_abs - / r * * 0.5 b - 6.25 1.0 1.0 ) 0.01 r )
}

@ rises Solid fo f e f h f half → f {
    : ~ Physics w ( phys_new ( awake ) )
    : i g ( ground w 0.5 e )
    : i a ( put w ( v3 0.0 + h half 0.0 ) fo ( stuff 0.5 e ) )
    : ~ b hit F
    : ~ f top 0.0
    : ~ i k 0
    ~ < k 200 {
        ( phys_step w DT )
        : f v . . ( body_speed w a ) v y
        ? > v 0.0 { = hit T } {}
        ? hit { = top ( f_max top - ( y_of w a ) half ) ? & < v 0.0 > top 0.01 { = k 1000 } {} } {}
        = k + k 1
    }
    ^ top
}

@ bouncing → v {
    : f a ( rises ( solid_ball 0.5 ) 0.8 1.0 0.5 )
    ( ok `a ball with bounce 0.8 comes back to 0.64 of its height` < ( float_abs - / a 0.64 1.0 ) 0.01 a )
    : f b ( rises ( solid_ball 0.5 ) 0.5 1.0 0.5 )
    ( ok `…with 0.5 to 0.25` < ( float_abs - / b 0.25 1.0 ) 0.03 b )
    : f c ( rises ( solid_ball 0.1 ) 1.0 4.0 0.1 )
    ( ok `…with 1 to all of it` < ( float_abs - / c 4.0 1.0 ) 0.005 c )
    : f d ( rises ( solid_box ( v3_all 0.5 ) ) 0.8 1.0 0.5 )
    ( ok `a box that lands flat, 0.8` < ( float_abs - / d 0.64 1.0 ) 0.01 d )
}

// ── piles ──

@ far_from Physics w ( Vec i ) b ( Vec V3 ) at → f {
    : ~ f d 0.0
    : ~ i k 0
    ~ < k ( vec_len [i] b ) { = d ( f_max d ( v3_dist ( vec_at [V3] at k ) . ( body_pose w ( vec_at [i] b k ) ) p ) ) = k + k 1 }
    ^ d
}

@ stack i n i steps f most → v {
    : ~ Physics w ( phys_new ( awake ) )
    : i g ( ground w 0.6 0.0 )
    : ( Vec i ) b ( vec_new [i] )
    : ( Vec V3 ) at ( vec_new [V3] )
    : ~ i k 0
    ~ < k n {
        : V3 p ( v3 0.0 + 0.5 # f k 0.0 )
        ( vec_push [V3] at p )
        ( vec_push [i] b ( put w p ( solid_box ( v3_all 0.5 ) ) ( stuff 0.6 0.0 ) ) )
        = k + k 1
    }
    ( run w steps )
    : f d ( far_from w b at )
    ( ok ? == n 20 `a stack of 20 boxes after 60 s, furthest from its place, m` `a stack` < d most d )
}

@ pyramid i n i steps f most → v {
    : ~ Physics w ( phys_new ( awake ) )
    : i g ( ground w 0.6 0.0 )
    : ( Vec i ) b ( vec_new [i] )
    : ( Vec V3 ) at ( vec_new [V3] )
    : ~ i r 0
    ~ < r n {
        : ~ i k 0
        ~ < k - n r {
            : V3 p ( v3 * 1.05 - # f k * 0.5 # f - - n r 1 + 0.5 # f r 0.0 )
            ( vec_push [V3] at p )
            ( vec_push [i] b ( put w p ( solid_box ( v3_all 0.5 ) ) ( stuff 0.6 0.0 ) ) )
            = k + k 1
        }
        = r + r 1
    }
    ( run w steps )
    : f d ( far_from w b at )
    ( ok `a pyramid of 20 rows after 60 s, m` < d most d )
}

// A round arch of wedges, held by nothing but their weight.
@ arch → v {
    : ~ Physics w ( phys_new ( awake ) )
    : i g ( ground w 0.8 0.0 )
    : i n 15
    : ( Vec i ) b ( vec_new [i] )
    : ( Vec V3 ) at ( vec_new [V3] )
    : ~ i k 0
    ~ < k n {
        : V2 p ( cos_sin * 3.141592653589793 / # f k # f n )
        : V2 q ( cos_sin * 3.141592653589793 / # f + k 1 # f n )
        : ( Vec V3 ) c ( vec_new [V3] )
        : ~ V3 mid ( v3_zero )
        : ~ i j 0
        ~ < j 8 {
            : V2 u ? == & j 1 0 p q
            : f r ? == & j 2 0 3.0 4.0
            : V3 x ( v3 * r . u x * r . u y ? == & j 4 0 -0.5 0.5 )
            ( vec_push [V3] c x )
            = mid ( v3_mad mid x 0.125 )
            = j + j 1
        }
        = j 0
        ~ < j 8 { ( vec_put [V3] c j ( v3_sub ( vec_at [V3] c j ) mid ) ) = j + j 1 }
        ( vec_push [V3] at mid )
        ( vec_push [i] b ( put w mid ( solid_hull ( must ( phys_hull w c ) ) ) ( stuff 0.8 0.0 ) ) )
        = k + k 1
    }
    ( run w 1800 )
    : f d ( far_from w b at )
    ( ok `an arch of 15 wedges after 30 s, m` < d 0.03 d )
}

// Four floors of thin cards that lean against each other.
@ cards → v {
    : ~ Physics w ( phys_new ( awake ) )
    : i g ( ground w 0.8 0.0 )
    : ( Vec i ) b ( vec_new [i] )
    : ( Vec V3 ) at ( vec_new [V3] )
    : f lean 0.35
    : V2 cs ( cos_sin lean )
    : f half 0.5
    : f th 0.02
    : f tall * 2.0 + * half . cs x * th . cs y
    : f wide + * half . cs y * th . cs x
    : ~ i floor 0
    : ~ f y 0.0
    ~ < floor 4 {
        : i pairs - 4 floor
        : ~ i k 0
        ~ < k pairs {
            : f x * * 4.0 wide - # f k * 0.5 # f - pairs 1
            : ~ i side 0
            ~ < side 2 {
                : f sg ? == side 0 1.0 -1.0
                : ~ BodySpec s ( body_spec DYNAMIC ( v3 - x * sg wide + y * 0.5 tall 0.0 ) )
                = . s turn ( quat_about ( v3 0.0 0.0 1.0 ) * - 0.0 sg lean )
                ( vec_push [V3] at . s at )
                ( vec_push [i] b ( must ( phys_put w s ( solid_box ( v3 th half 0.4 ) ) ( stuff 0.8 0.0 ) ) ) )
                = side + side 1
            }
            ? < k - pairs 1 {
                // a card across two tips
                : V3 p ( v3 + x * 2.0 wide + + y tall th 0.0 )
                ( vec_push [V3] at p )
                ( vec_push [i] b ( put w p ( solid_box ( v3 - * 2.0 wide 0.005 th 0.4 ) ) ( stuff 0.8 0.0 ) ) )
            } {}
            = k + k 1
        }
        = y + + y tall * 2.0 th
        = floor + floor 1
    }
    ( run w 1800 )
    : f d ( far_from w b at )
    ( ok `a house of cards, four floors, after 30 s, m` < d 0.05 d )
}

@ sleeping → v {
    : ~ Physics w ( phys_new ( phys_opts ) )
    : i g ( ground w 0.6 0.0 )
    : ( Vec i ) b ( vec_new [i] )
    : ~ i k 0
    ~ < k 5 { ( vec_push [i] b ( put w ( v3 0.0 + 0.5 # f k 0.0 ) ( solid_box ( v3_all 0.5 ) ) ( stuff 0.6 0.0 ) ) ) = k + k 1 }
    ( run w 120 )
    ( ok `a stack at rest falls asleep` == 0 . ( phys_state w ) awake 0.0 )
    ( body_remove w ( vec_at [i] b 0 ) )
    ( run w 60 )
    ( ok `…and falls down when the lowest box is taken away` < ( y_of w ( vec_at [i] b 4 ) ) 3.6 ( y_of w ( vec_at [i] b 4 ) ) )
    ( run w 200 )
    ( ok `…and sleeps again` & == 0 . ( phys_state w ) awake < ( float_abs - ( y_of w ( vec_at [i] b 4 ) ) 3.5 ) 0.01 0.0 )
    : ~ BodySpec s ( body_spec DYNAMIC ( v3 -5.0 2.5 0.0 ) )
    = . s speed ( v3 15.0 0.0 0.0 )
    : i ball ( must ( phys_put w s ( solid_ball 0.3 ) ( stuff 0.5 0.0 ) ) )
    ( run w 40 )
    ( ok `…until something hits it` > ( v3_len . ( body_speed w ( vec_at [i] b 3 ) ) v ) 0.0 ( v3_len . ( body_speed w ( vec_at [i] b 3 ) ) v ) )
}

// ── fast and thin ──

@ through i motion f speed f radius f thick → i {
    : ~ Physics w ( phys_new ( floating ) )
    : ~ BodySpec ws ( body_spec motion ( v3_zero ) )
    = . ws mass 1000.0
    : i wall ( must ( phys_put w ws ( solid_box ( v3 * 0.5 thick 2.0 2.0 ) ) ( stuff 0.5 0.0 ) ) )
    : ~ i gone 0
    : ~ i k 0
    ~ < k 50 {
        : ~ BodySpec s ( body_spec DYNAMIC ( v3 + -10.0 * 0.1062 # f k 0.1 0.2 ) )
        = . s speed ( v3 speed 0.0 0.0 )
        : i a ( must ( phys_put w s ( solid_ball radius ) ( matter 7800.0 0.5 0.3 ) ) )
        ( run w 10 )
        ? > . . ( body_pose w a ) p x . . ( body_pose w wall ) p x { = gone + gone 1 } {}
        ( body_remove w a )
        : b _p ( body_set_pose w wall ( v3_zero ) ( quat_one ) )
        : b _s ( body_set_speed w wall ( v3_zero ) ( v3_zero ) )
        = k + k 1
    }
    ^ gone
}

@ walls → v {
    : i a ( through STATIC 300.0 0.025 0.01 )
    ( ok `balls of 5 cm at 300 m/s through a wall of 1 cm, of 50` == a 0 # f a )
    : i b ( through DYNAMIC 300.0 0.025 0.01 )
    ( ok `…through one that can move` == b 0 # f b )
}

// 60 bodies in random attitudes against a wall of 4 cm, one by one: how many are
// behind it a second later, the most energy one had of what it came with, and the
// longest one that is on its way stood still, in steps.
: Thrown { i gone f energy i held }

@ throw Solid fo f speed f spin f hz i wall → Thrown {
    : ~ Thrown r @ Thrown { 0 0.0 0 }
    : ~ i n 1000
    : ~ i k 0
    ~ < k 60 {
        : ~ Physics w ( phys_new ( floating ) )
        : Matter m ( stuff 0.5 0.0 )
        ? == wall 0 { : i _w ( must ( phys_put w ( body_spec STATIC ( v3_zero ) ) ( solid_box ( v3 0.02 50.0 50.0 ) ) m ) ) } {
            // the same as triangles, which stop what comes from their front only
            : ( Vec V3 ) p ( vec_new [V3] )
            ( vec_push [V3] p ( v3 0.0 -50.0 -50.0 ) ) ( vec_push [V3] p ( v3 0.0 -50.0 50.0 ) ) ( vec_push [V3] p ( v3 0.0 50.0 -50.0 ) ) ( vec_push [V3] p ( v3 0.0 50.0 50.0 ) )
            : ( Vec i ) x ( vec_new [i] )
            ( vec_push [i] x 0 ) ( vec_push [i] x 1 ) ( vec_push [i] x 2 ) ( vec_push [i] x 2 ) ( vec_push [i] x 1 ) ( vec_push [i] x 3 )
            : i _w ( must ( phys_put w ( body_spec STATIC ( v3_zero ) ) ( solid_mesh ( must ( phys_mesh w p x F ) ) ) m ) )
        }
        : ~ BodySpec s ( body_spec DYNAMIC ( v3 ( rand_between 5 n -3.0 -2.0 ) 0.0 0.0 ) )
        = . s speed ( v3 speed 0.0 0.0 )
        = . s turn ( quat_about ( v3 ( rand_between 5 + n 1 -1.0 1.0 ) ( rand_between 5 + n 2 -1.0 1.0 ) ( rand_between 5 + n 3 -1.0 1.0 ) ) ( rand_between 5 + n 4 0.0 6.0 ) )
        = . s spin ( v3_scale ( v3_unit ( v3 ( rand_between 5 + n 5 -1.0 1.0 ) ( rand_between 5 + n 6 -1.0 1.0 ) ( rand_between 5 + n 7 -1.0 1.0 ) ) ) spin )
        = n + n 8
        : i a ( must ( phys_put w s fo m ) )
        : f e0 . ( phys_sums w ) kinetic
        : ~ i held 0
        : ~ i j 0
        ~ < j # i hz {
            : Placing at ( body_pose w a )
            ( phys_step w / 1.0 hz )
            : Placing to ( body_pose w a )
            = . r energy ( f_max . r energy / . ( phys_sums w ) kinetic e0 )
            : b still & > ( v3_len . ( body_speed w a ) v ) 0.2 < + ( v3_dist . at p . to p ) - 1.0 ( float_abs ( quat_dot . at q . to q ) ) 1.0e-6
            = held ? still + held 1 0
            ? > held . r held { = . r held held } {}
            = j + j 1
        }
        ? > . . ( body_pose w a ) p x 0.0 { = . r gone + . r gone 1 } {}
        = k + k 1
    }
    ^ r
}

@ long_and_flat → v {
    : Solid plate ( solid_box ( v3 0.5 0.02 0.5 ) )
    : Solid rod ( solid_box ( v3 0.05 0.4 0.05 ) )
    : ~ i gone 0
    : ~ f energy 0.0
    : ~ i held 0
    : ~ i k 0
    ~ < k 14 {
        : f hz ? < k 11 60.0 120.0
        : i wall ? & > k 8 < k 11 1 0
        : Thrown r ? == k 0 ( throw ( solid_box ( v3 0.25 0.02 0.25 ) ) 15.0 5.0 hz wall )
        ? == k 1 ( throw plate 20.0 0.0 hz wall )
        ? | == k 2 == k 9 ( throw plate 60.0 0.0 hz wall )
        ? | == k 3 | == k 10 == k 11 ( throw rod 60.0 10.0 hz wall )
        ? == k 4 ( throw rod 5.0 60.0 hz wall )
        ? == k 5 ( throw ( solid_capsule 0.05 0.4 ) 60.0 60.0 hz wall )
        ? == k 6 ( throw ( solid_cylinder 0.05 0.4 ) 60.0 60.0 hz wall )
        ? == k 7 ( throw ( solid_box ( v3 0.005 1.0 0.005 ) ) 60.0 30.0 hz wall )
        ? == k 8 ( throw ( solid_box ( v3_all 0.2 ) ) 60.0 60.0 hz wall )
        ? == k 12 ( throw rod 300.0 10.0 hz wall )
        ( throw plate 300.0 100.0 hz wall )
        = gone + gone . r gone
        = energy ( f_max energy . r energy )
        ? > . r held held { = held . r held } {}
        = k + k 1
    }
    ( ok `840 plates, rods, needles and cubes against a wall of 4 cm: behind it` == gone 0 # f gone )
    ( ok `  the most energy one had, of what it came with` < energy 1.0001 energy )
    ( ok `  the longest one hung in the air, steps` < held 15 # f held )
}

// ── ground made of triangles ──

@ over_seams → v {
    : ~ Physics w ( phys_new ( awake ) )
    : ( Vec V3 ) p ( vec_new [V3] )
    : ( Vec i ) x ( vec_new [i] )
    : ( Vec f ) h ( vec_new [f] )
    : ~ i j 0
    ~ < j 41 {
        : ~ i k 0
        ~ < k 41 {
            ( vec_push [V3] p ( v3 - * 0.5 # f k 10.0 0.0 - * 0.5 # f j 10.0 ) )
            ( vec_push [f] h 0.0 )
            ? & < j 40 < k 40 {
                : i a + * j 41 k
                ( vec_push [i] x a ) ( vec_push [i] x + a 41 ) ( vec_push [i] x + a 1 )
                ( vec_push [i] x + a 1 ) ( vec_push [i] x + a 41 ) ( vec_push [i] x + a 42 )
            } {}
            = k + k 1
        }
        = j + j 1
    }
    : i mesh ( must ( phys_mesh w p x F ) )
    : i field ( must ( phys_field w 41 41 ( v2 0.5 0.5 ) h ) )
    : i a ( must ( phys_put w ( body_spec STATIC ( v3_zero ) ) ( solid_mesh mesh ) ( stuff 0.0 0.0 ) ) )
    : i b ( must ( phys_put w ( body_spec STATIC ( v3 -10.0 5.0 -10.0 ) ) ( solid_field field ) ( stuff 0.0 0.0 ) ) )
    : ( Vec i ) boxes ( vec_new [i] )
    : ~ i t 0
    ~ < t 2 {
        : f y ? == t 0 0.0 5.0
        : ~ i q 0
        ~ < q 4 {
            : Solid fo ? == q 0 ( solid_box ( v3 0.4 0.3 0.4 ) ) ? == q 1 ( solid_ball 0.3 ) ? == q 2 ( solid_cylinder 0.4 0.3 ) ( solid_box ( v3 0.7 0.3 0.7 ) )
            : ~ BodySpec s ( body_spec DYNAMIC ( v3 -8.0 + y 0.3 + -7.0 * 4.1 # f q ) )
            = . s speed ( v3 5.0 0.0 0.37 )
            = . s turn ( quat_about ( v3 0.0 1.0 0.0 ) * 0.3 # f q )
            ( vec_push [i] boxes ( must ( phys_put w s fo ( stuff 0.0 0.0 ) ) ) )
            = q + q 1
        }
        = t + t 1
    }
    : ~ f jump 0.0
    : ~ i k 0
    ~ < k 180 {
        ( phys_step w DT )
        ~ o boxes { = jump ( f_max jump ( float_abs . . ( body_speed w o ) v y ) ) }
        = k + k 1
    }
    : ~ f slow 0.0
    ~ o boxes { = slow ( f_max slow ( v3_dist . ( body_speed w o ) v ( v3 5.0 0.0 0.37 ) ) ) }
    ( ok `things slide over the seams of a mesh and a field: fastest up or down, m/s` < jump 0.02 jump )
    ( ok `  and lose no speed, m/s` < slow 0.01 slow )
}

// Hulls whose origin is at their foot, or outside them, dropped on a surface that stops
// them from the front only, one that does from both sides, and a field.
@ feet → v {
    : ~ f worst 0.0
    : ~ i way 0
    ~ < way 3 {
        : ~ i j 0
        ~ < j 4 {
            : ~ Physics w ( phys_new ( awake ) )
            : ( Vec V3 ) p ( vec_new [V3] )
            ( vec_push [V3] p ( v3 -6.0 0.0 -6.0 ) ) ( vec_push [V3] p ( v3 -6.0 0.0 6.0 ) ) ( vec_push [V3] p ( v3 6.0 0.0 -6.0 ) ) ( vec_push [V3] p ( v3 6.0 0.0 6.0 ) )
            : ( Vec i ) x ( vec_new [i] )
            ( vec_push [i] x 0 ) ( vec_push [i] x 1 ) ( vec_push [i] x 2 ) ( vec_push [i] x 2 ) ( vec_push [i] x 1 ) ( vec_push [i] x 3 )
            ? < way 2 {
                : i _s ( must ( phys_put w ( body_spec STATIC ( v3_zero ) ) ( solid_mesh ( must ( phys_mesh w p x == way 1 ) ) ) ( stuff 0.6 0.0 ) ) )
            } {
                : i _s ( must ( phys_put w ( body_spec STATIC ( v3 -6.0 0.0 -6.0 ) ) ( solid_field ( must ( phys_field w 13 13 ( v2 1.0 1.0 ) ( vec_zeroed [f] 169 ) ) ) ) ( stuff 0.6 0.0 ) ) )
            }
            // a cone of 24 sides whose foot is `low` above its origin
            : f low ? == j 3 1.5 0.0
            : ( Vec V3 ) c ( vec_new [V3] )
            : ~ i k 0
            ~ < k 24 { : f a * 0.2617993877991494 # f k ( vec_push [V3] c ( v3 * 0.5 ( float_cos a ) low * 0.5 ( float_sin a ) ) ) = k + k 1 }
            ( vec_push [V3] c ( v3 0.0 + low 1.0 0.0 ) )
            : f drop ? == j 0 0.02 ? == j 1 0.1 0.5
            : i cone ( must ( phys_put w ( body_spec DYNAMIC ( v3 0.3 - drop low 0.2 ) ) ( solid_hull ( must ( phys_hull w c ) ) ) ( stuff 0.6 0.0 ) ) )
            = k 0
            ~ < k 240 { ( phys_step w DT ) = k + k 1 }
            : Placing at ( body_pose w cone )
            = worst ( f_max worst ( float_abs + low . . at p y ) )
            = j + j 1
        }
        = way + way 1
    }
    ( ok `a cone stands on its foot, wherever its origin is, m` < worst 0.01 worst )
}

// ── joints ──

@ joints → v {
    : ~ Physics w ( phys_new ( awake ) )
    : Matter m ( stuff 0.5 0.0 )
    // a pendulum from a static body: it stays as long as it is, and keeps its energy
    : i post ( must ( phys_put w ( body_spec STATIC ( v3 0.0 10.0 0.0 ) ) ( solid_ball 0.1 ) m ) )
    : i bob ( put w ( v3 2.0 10.0 0.0 ) ( solid_ball 0.1 ) m )
    : i j ( must ( joint_ball w post bob ( v3 0.0 10.0 0.0 ) ) )
    : ~ f off 0.0
    : ~ f top -1.0e300
    : ~ i k 0
    ~ < k 1200 {
        ( phys_step w DT )
        = off ( f_max off ( joint_state w j ) )
        ? > k 900 { = top ( f_max top ( y_of w bob ) ) } {}
        = k + k 1
    }
    ( ok `a pendulum of 2 m: its joint opens at most, m` < off 0.01 off )
    ( ok `  how high it still swings after 20 s, of 10 m` > top 9.8 top )
    // a chain that carries a heavy ball
    : ~ i last ( must ( phys_put w ( body_spec STATIC ( v3 20.0 10.0 0.0 ) ) ( solid_ball 0.05 ) m ) )
    : ( Vec i ) js ( vec_new [i] )
    = k 0
    ~ < k 20 {
        : i link ( put w ( v3 + 20.1 * 0.2 # f k 10.0 0.0 ) ( solid_capsule 0.04 0.06 ) m )
        ( vec_push [i] js ( must ( joint_ball w last link ( v3 + 20.0 * 0.2 # f k 10.0 0.0 ) ) ) )
        = last link
        = k + k 1
    }
    : i heavy ( put w ( v3 24.3 10.0 0.0 ) ( solid_ball 0.3 ) m )
    ( vec_push [i] js ( must ( joint_ball w last heavy ( v3 24.0 10.0 0.0 ) ) ) )
    ( run w 900 )
    : ~ f open 0.0
    ~ x js { = open ( f_max open ( joint_state w x ) ) }
    ( ok `a chain of 20 links with a ball 130 times as heavy as one, swinging: m open` < open 0.15 open )
    // a hinge with a motor, and one with limits
    : i base ( must ( phys_put w ( body_spec STATIC ( v3 0.0 10.0 10.0 ) ) ( solid_ball 0.1 ) m ) )
    : i fan ( put w ( v3 0.0 10.0 10.5 ) ( solid_box ( v3 1.0 0.1 0.1 ) ) m )
    : i h ( must ( joint_hinge w base fan ( v3 0.0 10.0 10.5 ) ( v3 0.0 0.0 1.0 ) ) )
    : b _m ( joint_motor w h 5.0 1.0e4 )
    : i door ( put w ( v3 1.0 10.0 20.0 ) ( solid_box ( v3 1.0 0.1 0.1 ) ) m )
    : i wall ( must ( phys_put w ( body_spec STATIC ( v3 0.0 10.0 20.0 ) ) ( solid_ball 0.1 ) m ) )
    : i d ( must ( joint_hinge w wall door ( v3 0.0 10.0 20.0 ) ( v3 0.0 0.0 1.0 ) ) )
    : b _l ( joint_limits w d -0.5 0.5 )
    // a slider that falls to its stop, a spring, a fixed one, a shoulder
    : i rail ( must ( phys_put w ( body_spec STATIC ( v3 0.0 10.0 30.0 ) ) ( solid_ball 0.1 ) m ) )
    : i cab ( put w ( v3 0.5 10.0 30.0 ) ( solid_box ( v3 0.2 0.2 0.2 ) ) m )
    : i sl ( must ( joint_slider w rail cab ( v3 0.0 10.0 30.0 ) ( v3 0.0 1.0 0.0 ) ) )
    : b _s ( joint_limits w sl -2.0 1.0 )
    : i hung ( put w ( v3 0.0 9.0 40.0 ) ( solid_ball 0.2 ) m )
    : i hook ( must ( phys_put w ( body_spec STATIC ( v3 0.0 10.0 40.0 ) ) ( solid_ball 0.1 ) m ) )
    : i sp ( must ( joint_distance w hook hung ( v3 0.0 10.0 40.0 ) ( v3 0.0 9.0 40.0 ) ) )
    : b _sp ( joint_spring w sp 1.0 1.0 1.0 )
    : i arm ( put w ( v3 0.5 10.0 50.0 ) ( solid_box ( v3 0.5 0.1 0.1 ) ) m )
    : i side ( must ( phys_put w ( body_spec STATIC ( v3 -0.5 10.0 50.0 ) ) ( solid_box ( v3 0.5 0.1 0.1 ) ) m ) )
    : i fx ( must ( joint_fixed w side arm ( v3 0.0 10.0 50.0 ) ) )
    : i limb ( put w ( v3 0.5 10.0 60.0 ) ( solid_capsule 0.1 0.3 ) m )
    : i body ( must ( phys_put w ( body_spec STATIC ( v3 0.0 10.0 60.0 ) ) ( solid_ball 0.1 ) m ) )
    : i co ( must ( joint_cone w body limb ( v3 0.0 10.0 60.0 ) ( v3 1.0 0.0 0.0 ) 0.7 ) )
    ( run w 600 )
    ( ok `a motor turns a hinge, radians a second` ( near . . ( body_speed w fan ) w z 5.0 0.01 ) . . ( body_speed w fan ) w z )
    ( ok `a door hangs at its limit` ( near ( joint_state w d ) -0.5 0.01 ) ( joint_state w d ) )
    ( ok `a slider at its stop, and still level` & ( near ( joint_state w sl ) -2.0 0.005 ) > . . ( body_pose w cab ) q w 0.99999 ( joint_state w sl ) )
    // g / (2π f)² below its rest
    ( ok `a weight on a spring of 1 Hz, m` ( near ( joint_state w sp ) + 1.0 / 9.81 39.47841760435743 0.005 ) ( joint_state w sp ) )
    ( ok `a beam fixed to a wall stays level` < ( v3_dist . ( body_pose w arm ) p ( v3 0.5 10.0 50.0 ) ) 0.005 ( v3_dist . ( body_pose w arm ) p ( v3 0.5 10.0 50.0 ) ) )
    ( ok `an arm hangs at the edge of its cone` ( near ( joint_state w co ) 0.7 0.02 ) ( joint_state w co ) )
    // taken apart, it falls
    ( joint_remove w fx )
    ( run w 60 )
    ( ok `without its joint the beam falls` < ( y_of w arm ) 6.0 ( y_of w arm ) )
}

@ car → v {
    : ~ Physics w ( phys_new ( awake ) )
    : i g ( ground w 1.0 0.0 )
    : i hull ( put w ( v3 0.0 0.8 0.0 ) ( solid_box ( v3 1.0 0.25 2.0 ) ) ( matter 300.0 0.5 0.0 ) )
    : ( Vec i ) js ( vec_new [i] )
    : ~ i k 0
    ~ < k 4 {
        : V3 p ( v3 ? == & k 1 0 -1.2 1.2 0.4 ? < k 2 -1.4 1.4 )
        : i wh ( put w p ( solid_ball 0.4 ) ( matter 100.0 1.0 0.0 ) )
        : i j ( must ( joint_wheel w hull wh p ( v3 1.0 0.0 0.0 ) ( v3 0.0 1.0 0.0 ) 6.0 0.7 ) )
        : b _l ( joint_limits w j -0.3 0.3 )
        : b _m ( joint_motor w j -20.0 400.0 )
        ( vec_push [i] js j )
        = k + k 1
    }
    ( run w 300 )
    : Placing p ( body_pose w hull )
    ( ok `a car drives straight ahead at 20 rad/s · 0.4 m, m/s` & ( near . . ( body_speed w hull ) v z -8.0 0.1 ) < ( float_abs . . p p x ) 0.05 . . ( body_speed w hull ) v z )
    : b _a ( joint_steer w ( vec_at [i] js 0 ) 0.2 )
    : b _b ( joint_steer w ( vec_at [i] js 1 ) 0.2 )
    ( run w 120 )
    ( ok `…and turns when its wheels are steered` > ( float_abs . . ( body_speed w hull ) w y ) 0.3 . . ( body_speed w hull ) w y )
    ( ok `…standing on its springs` & > . . ( body_pose w hull ) p y 0.4 > . ( quat_turned . ( body_pose w hull ) q ( v3 0.0 1.0 0.0 ) ) y 0.98 . . ( body_pose w hull ) p y )
}

// ── what else a world does ──

@ others → v {
    : ~ Physics w ( phys_new ( phys_opts ) )
    : Matter m ( stuff 0.5 0.0 )
    : i g ( ground w 0.5 0.0 )
    // a sensor, a filter, events
    : i gate ( must ( phys_body w ( body_spec STATIC ( v3 0.0 2.0 0.0 ) ) ) )
    : i _s ( must ( body_add_at w gate ( solid_box ( v3 1.0 0.5 1.0 ) ) m ( v3_zero ) ( quat_one ) @ Touches { 1 -1 0 T } ) )
    : i a ( put w ( v3 0.0 5.0 0.0 ) ( solid_ball 0.3 ) m )
    : i ghost ( must ( phys_body w ( body_spec DYNAMIC ( v3 5.0 5.0 0.0 ) ) ) )
    : i _g ( must ( body_add_at w ghost ( solid_ball 0.3 ) m ( v3_zero ) ( quat_one ) @ Touches { 2 2 0 F } ) )
    : ( Vec Touching ) ev ( vec_new [Touching] )
    : ~ i in 0
    : ~ i out 0
    : ~ i land 0
    : ~ f hard 0.0
    : ~ i k 0
    ~ < k 100 {
        ( phys_step w DT )
        ( phys_events w ev )
        ~ e ev {
            ? | == . e a gate == . e b gate { ? == . e kind 1 { = in + in 1 } { = out + out 1 } } {}
            ? & | == . e a g == . e b g == . e kind 1 { = land + land 1 = hard . e speed } {}
        }
        = k + k 1
    }
    ( ok `a sensor is told of what comes and goes` & == in 1 == out 1 # f + in out )
    ( ok `a landing is told once, with its speed` & == land 1 ( near hard ( float_sqrt * 19.62 4.7 ) 0.1 ) hard )
    ( ok `a body whose mask leaves the ground out falls through it` < ( y_of w ghost ) -5.0 ( y_of w ghost ) )
    // a kinematic floor carries what is on it
    : i lift ( must ( phys_put w ( body_spec KINEMATIC ( v3 20.0 0.5 0.0 ) ) ( solid_box ( v3 2.0 0.1 2.0 ) ) m ) )
    : i load ( put w ( v3 20.0 1.0 0.0 ) ( solid_box ( v3_all 0.4 ) ) m )
    ( run w 60 )
    = k 0
    ~ < k 120 {
        : b _t ( body_move_to w lift ( v3 + 20.0 * 0.01 # f k + 0.5 * 0.02 # f k 0.0 ) ( quat_one ) DT )
        ( phys_step w DT )
        = k + k 1
    }
    ( ok `a lift carries a box up and along` & ( near . . ( body_pose w load ) p x 21.19 0.05 ) ( near ( y_of w load ) 3.38 0.05 ) ( y_of w load ) )
    // small questions
    ( ok `a tag and a push are kept` & == 0 ( body_tag w load ) ( body_force w load ( v3 0.0 1.0 0.0 ) ( v3_zero ) ) 0.0 )
    // two solids on one body: a hammer's centre is near its head
    : i hammer ( must ( phys_body w ( body_spec DYNAMIC ( v3 40.0 5.0 0.0 ) ) ) )
    : i _1 ( must ( body_add_at w hammer ( solid_box ( v3 0.5 0.05 0.05 ) ) ( matter 500.0 0.5 0.0 ) ( v3_zero ) ( quat_one ) ( touches_all ) ) )
    : i _2 ( must ( body_add_at w hammer ( solid_box ( v3 0.1 0.1 0.2 ) ) ( matter 8000.0 0.5 0.0 ) ( v3 0.6 0.0 0.0 ) ( quat_one ) ( touches_all ) ) )
    ( ok `a body of two solids: its mass` ( near ( body_mass w hammer ) 133.0 1.0e-9 ) ( body_mass w hammer ) )
    ( ok `  and centre` ( near . ( body_middle w hammer ) x + 40.0 / * 128.0 0.6 133.0 1.0e-9 ) . ( body_middle w hammer ) x )
    ( ok `  its origin where it was put` < ( v3_dist . ( body_pose w hammer ) p ( v3 40.0 5.0 0.0 ) ) 1.0e-12 0.0 )
}

@ hit_t ? Hit h → f { ^ ?? h { T x → . x t F → 2.0 } }

@ questions → v {
    : Physics w ( phys_new ( phys_opts ) )
    : Matter m ( stuff 0.5 0.0 )
    : ( Vec V3 ) p ( vec_new [V3] )
    : ~ i k 0
    ~ < k 40 { ( vec_push [V3] p ( v3_scale ( v3_unit ( v3 ( rand_between 7 * 3 k -1.0 1.0 ) ( rand_between 7 + 1 * 3 k -1.0 1.0 ) ( rand_between 7 + 2 * 3 k -1.0 1.0 ) ) ) 0.6 ) ) = k + k 1 }
    : i hull ( must ( phys_hull w p ) )
    = k 0
    ~ < k 200 {
        : i t % k 5
        : Solid fo ? == t 0 ( solid_box ( v3 0.6 0.3 0.4 ) ) ? == t 1 ( solid_ball 0.5 ) ? == t 2 ( solid_capsule 0.3 0.4 ) ? == t 3 ( solid_cylinder 0.4 0.5 ) ( solid_hull hull )
        : ~ BodySpec s ( body_spec STATIC ( v3 ( rand_between 8 * 3 k -6.0 6.0 ) ( rand_between 8 + 1 * 3 k 1.0 8.0 ) ( rand_between 8 + 2 * 3 k -6.0 6.0 ) ) )
        = . s turn ( quat_about ( v3 1.0 # f % k 3 0.5 ) * 0.37 # f k )
        : i _b ( must ( phys_put w s fo m ) )
        = k + k 1
    }
    : ( Vec f ) h ( vec_new [f] )
    = k 0
    ~ < k 441 { ( vec_push [f] h ( noise2 3 * 0.31 # f % k 21 * 0.31 # f / k 21 ) ) = k + k 1 }
    : i _f ( must ( phys_put w ( body_spec STATIC ( v3 -10.0 0.0 -10.0 ) ) ( solid_field ( must ( phys_field w 21 21 ( v2 1.0 1.0 ) h ) ) ) m ) )
    // a ray against a ball of half a millimetre that goes the same way
    : ~ f worst 0.0
    : ~ i hits 0
    : ~ i apart 0
    = k 0
    ~ < k 2000 {
        : V3 a ( v3 ( rand_between 9 * 6 k -9.0 9.0 ) ( rand_between 9 + 1 * 6 k 1.0 10.0 ) ( rand_between 9 + 2 * 6 k -9.0 9.0 ) )
        : V3 b ( v3 ( rand_between 9 + 3 * 6 k -9.0 9.0 ) ( rand_between 9 + 4 * 6 k -2.0 10.0 ) ( rand_between 9 + 5 * 6 k -9.0 9.0 ) )
        : V3 way ( v3_sub b a )
        : f t ( hit_t ( phys_ray w a way -1 ) )
        : f u ( hit_t ( phys_cast w ( solid_ball 0.0005 ) ( quat_one ) a way -1 ) )
        ? & < t 2.0 < u 2.0 {
            = hits + hits 1
            // (grazing hits part by much more than the ball's radius)
            ? > * ( float_abs - t u ) ( v3_len way ) 0.02 { = apart + apart 1 } { = worst ( f_max worst * ( float_abs - t u ) ( v3_len way ) ) }
        } { ? != < t 2.0 < u 2.0 { = apart + apart 1 } {} }
        = k + k 1
    }
    ( ok `2000 rays against as many casts of a tiny ball: hits` > hits 500 # f hits )
    ( ok `  that do not agree` < apart 40 # f apart )
    // what a solid overlaps is what a cast of it hits at once
    : ( Vec i ) over ( vec_new [i] )
    : ~ i wrong 0
    : ~ i some 0
    = k 0
    ~ < k 1000 {
        : V3 a ( v3 ( rand_between 10 * 3 k -6.0 6.0 ) ( rand_between 10 + 1 * 3 k 0.0 8.0 ) ( rand_between 10 + 2 * 3 k -6.0 6.0 ) )
        : Quat q ( quat_about ( v3 0.3 1.0 0.2 ) * 0.1 # f k )
        : Solid fo ( solid_box ( v3 0.3 0.2 0.5 ) )
        ( phys_overlap w fo a q -1 over )
        : f t ( hit_t ( phys_cast w fo q a ( v3 0.0 1.0e-7 0.0 ) -1 ) )
        ? > ( vec_len [i] over ) 0 { = some + some 1 } {}
        ? != > ( vec_len [i] over ) 0 < t 2.0 { = wrong + wrong 1 } {}
        = k + k 1
    }
    ( ok `1000 boxes against 200 bodies and a field: overlaps` & > some 100 < some 900 # f some )
    ( ok `  that a cast from there does not see` < wrong 6 # f wrong )
}

@ casts_away → v {
    : ~ Physics w ( phys_new ( phys_opts ) )
    : i g ( ground w 0.5 0.0 )
    : ~ i wrong 0
    : ~ i k 0
    ~ < k 4 {
        // 5 mm above the floor, or a hundredth of that
        : f up ? == & k 1 0 0.505 0.50005
        : Solid fo ? < k 2 ( solid_ball 0.5 ) ( solid_box ( v3_all 0.5 ) )
        ? < ( hit_t ( phys_cast w fo ( quat_one ) ( v3 0.0 up 0.0 ) ( v3 0.0 5.0 0.0 ) -1 ) ) 2.0 { = wrong + wrong 1 } {}
        ? < ( hit_t ( phys_cast w fo ( quat_one ) ( v3 0.0 up 0.0 ) ( v3 5.0 0.0 0.0 ) -1 ) ) 2.0 { = wrong + wrong 1 } {}
        : f down ( hit_t ( phys_cast w fo ( quat_one ) ( v3 0.0 up 0.0 ) ( v3 0.0 -5.0 0.0 ) -1 ) )
        ? ( near down / - up 0.5 5.0 1.0e-6 ) {} { = wrong + wrong 1 }
        = k + k 1
    }
    ( ok `a ball and a box just above a floor, cast up, along and down: wrong` == wrong 0 # f wrong )
}

@ rouse i how → f {
    : ~ Physics w ( phys_new ( phys_opts ) )
    : Matter m ( stuff 0.5 0.0 )
    : i g ( ground w 0.5 0.0 )
    : i a ( put w ( v3 0.0 0.5 0.0 ) ( solid_box ( v3_all 0.5 ) ) m )
    : Solid box ( solid_box ( v3_all 0.5 ) )
    : i wall ( must ( phys_put w ( body_spec STATIC ( v3 0.0 50.0 0.0 ) ) box m ) )
    ( run w 120 )
    ? ( body_sleeps w a ) {} { ^ -1.0 }
    : V3 in ( v3 -0.6 0.5 0.0 )
    ? == how 0 { : b _p ( body_set_pose w wall in ( quat_one ) ) } ? == how 1 { : i _b ( must ( body_add_at w wall box m ( v3 -0.6 -49.5 0.0 ) ( quat_one ) ( touches_all ) ) ) } ? == how 2 { : i _b ( must ( phys_put w ( body_spec KINEMATIC in ) box m ) ) } {
        // (beside it: it sleeps on)
        : i _b ( must ( phys_put w ( body_spec STATIC ( v3 -1.02 0.5 0.0 ) ) box m ) )
        ( run w 5 )
        ^ ? ( body_sleeps w a ) 0.0 1.0
    }
    ( run w 120 )
    ^ . . ( body_pose w a ) p x
}

@ rousing → v {
    ( ok `a standing box set into a sleeping one pushes it out, m` ( near ( rouse 0 ) 0.4 0.02 ) ( rouse 0 ) )
    ( ok `…so does a new solid of one that stands` ( near ( rouse 1 ) 0.4 0.02 ) ( rouse 1 ) )
    ( ok `…and a new kinematic one` ( near ( rouse 2 ) 0.4 0.02 ) ( rouse 2 ) )
    ( ok `…but one beside it leaves it asleep` == ( rouse 3 ) 0.0 0.0 )
}

// ── the same everywhere ──

@ medley i threads i steps → i {
    : ~ PhysicsOpts o ( phys_opts )
    = . o threads threads
    : ~ Physics w ( phys_new o )
    : ( Vec f ) h ( vec_new [f] )
    : ~ i k 0
    ~ < k 1089 { : f x - # f % k 33 16.0 : f z - # f / k 33 16.0 ( vec_push [f] h * 0.04 + * x x * z z ) = k + k 1 }
    : i _f ( must ( phys_put w ( body_spec STATIC ( v3 -16.0 0.0 -16.0 ) ) ( solid_field ( must ( phys_field w 33 33 ( v2 1.0 1.0 ) h ) ) ) ( stuff 0.6 0.1 ) ) )
    : ( Vec V3 ) p ( vec_new [V3] )
    = k 0
    ~ < k 20 { ( vec_push [V3] p ( v3_scale ( v3_unit ( v3 ( rand_between 7 * 3 k -1.0 1.0 ) ( rand_between 7 + 1 * 3 k -1.0 1.0 ) ( rand_between 7 + 2 * 3 k -1.0 1.0 ) ) ) 0.4 ) ) = k + k 1 }
    : i hull ( must ( phys_hull w p ) )
    : ~ i before -1
    = k 0
    ~ < k 700 {
        : i t % k 5
        : Solid fo ? == t 0 ( solid_box ( v3 0.4 0.3 0.35 ) ) ? == t 1 ( solid_ball 0.35 ) ? == t 2 ( solid_capsule 0.25 0.25 ) ? == t 3 ( solid_cylinder 0.35 0.3 ) ( solid_hull hull )
        : ~ BodySpec s ( body_spec DYNAMIC ( v3 * 1.0 - # f % k 10 4.5 + 6.0 # f / k 100 * 1.0 - # f % / k 10 10 4.5 ) )
        = . s turn ( quat_about ( v3 1.0 # f % k 3 0.5 ) * 0.1 # f % k 31 )
        = . s speed ( v3 0.0 -5.0 # f % k 3 )
        : i b ( put w . s at fo ( stuff 0.5 0.1 ) )
        : b _p ( body_set_pose w b . s at . s turn )
        ? & == % k 7 0 >= before 0 { : i _j ( must ( joint_ball w before b ( v3_mad . s at ( v3 0.5 0.0 0.0 ) -1.0 ) ) ) } {}
        = before b
        = k + k 1
    }
    ( run w steps )
    ^ ( phys_hash w )
}

@ same i steps → v {
    : i one ( medley 1 steps )
    ( ok `700 bodies, 100 joints: the same bits a second time` == one ( medley 1 steps ) # f & one 1023 )
    ( ok `…with 2 threads` == one ( medley 2 steps ) 2.0 )
    ( ok `…with 5` == one ( medley 5 steps ) 5.0 )
    ( ok `…with 12` == one ( medley 12 steps ) 12.0 )
    // printed, so that builds can be compared
    ( nurl_print `hash ` )
    ( nurl_println ( nurl_str_int one ) )
}

@ main → i {
    // `quick` leaves the long runs out: for the sanitizers, which take their time
    : b quick & > ( nurl_argv_count ) 1 != 0 ( nurl_str_eq ( nurl_argv_get 1 ) `quick` )
    ( hulls )
    ( refusals )
    ( flight )
    ( tumbling )
    ( friction )
    ( bouncing )
    ( walls )
    ( long_and_flat )
    ( over_seams )
    ( feet )
    ( joints )
    ( car )
    ( others )
    ( questions )
    ( casts_away )
    ( sleeping )
    ( rousing )
    ? quick {} {
        ( stack 20 3600 0.01 )
        ( pyramid 20 3600 0.02 )
        ( arch )
        ( cards )
    }
    ( same 150 )
    ? == g_fail 0 { ( nurl_println `all good` ) } { ( nurl_print ( nurl_str_int g_fail ) ) ( nurl_println ` failed` ) }
    ^ ? == g_fail 0 0 1
}
