// benchmark-contract: nbody-symplectic-euler;bodies=5;steps=500000;dt=0.01;solar_mass=4*pi*pi;days_per_year=365.24;output=bits(energy)&(2^63-1)
//
// nbody — 500k symplectic-Euler steps of the Sun + four gas giants, then
// print the total energy of the system. Ten body pairs per step, each
// costing one sqrt and one divide: the only row in the suite whose
// critical path runs through the FPU's long-latency, non-pipelined units
// rather than the integer ALU.
//
// Struct-of-arrays rather than an array of structs: seven `Vec`s of
// five doubles. All 280 bytes live in L1 either way, so the layout does
// not move the number; it keeps the file readable against the Python and
// JavaScript ports, which are laid out the same way.
//
// Contract: the process prints exactly one line — the bit pattern of
// the final energy as a double, masked to 63 bits so the languages
// without an unsigned 64-bit type can print it too. The five ports
// evaluate the same operations in the same order, and +, -, *, / and
// sqrt are all correctly rounded by IEEE-754, so that line must agree
// to the bit across all five.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/floatbits.nu`

@ main → i {
    // The workload multiplier: bench/wasmbench.sh --scale N rewrites this 1.
    : u64 BENCH_SCALE 1
    : i STEPS * 500000 # i BENCH_SCALE
    : f DT 0.01
    : f PI 3.141592653589793
    : f SOLAR_MASS * * 4.0 PI PI
    : f DPY 365.24

    : ( Vec f ) x__vec ( vec_zeroed [f] 5 )
    : ( Slice f ) x ( slice_prefix [f] ( slice_from_vec [f] x__vec ) 5 )
    : ( Vec f ) y__vec ( vec_zeroed [f] 5 )
    : ( Slice f ) y ( slice_prefix [f] ( slice_from_vec [f] y__vec ) 5 )
    : ( Vec f ) z__vec ( vec_zeroed [f] 5 )
    : ( Slice f ) z ( slice_prefix [f] ( slice_from_vec [f] z__vec ) 5 )
    : ( Vec f ) vx__vec ( vec_zeroed [f] 5 )
    : ( Slice f ) vx ( slice_prefix [f] ( slice_from_vec [f] vx__vec ) 5 )
    : ( Vec f ) vy__vec ( vec_zeroed [f] 5 )
    : ( Slice f ) vy ( slice_prefix [f] ( slice_from_vec [f] vy__vec ) 5 )
    : ( Vec f ) vz__vec ( vec_zeroed [f] 5 )
    : ( Slice f ) vz ( slice_prefix [f] ( slice_from_vec [f] vz__vec ) 5 )
    : ( Vec f ) mass__vec ( vec_zeroed [f] 5 )
    : ( Slice f ) mass ( slice_prefix [f] ( slice_from_vec [f] mass__vec ) 5 )
    // sun
    ( slice_put [f] x 0 0.0 )
    ( slice_put [f] y 0 0.0 )
    ( slice_put [f] z 0 0.0 )
    ( slice_put [f] vx 0 0.0 )
    ( slice_put [f] vy 0 0.0 )
    ( slice_put [f] vz 0 0.0 )
    ( slice_put [f] mass 0 SOLAR_MASS )

    // jupiter
    ( slice_put [f] x 1 4.84143144246472090e+00 )
    ( slice_put [f] y 1 -1.16032004402742839e+00 )
    ( slice_put [f] z 1 -1.03622044471123109e-01 )
    ( slice_put [f] vx 1 * 1.66007664274403694e-03 DPY )
    ( slice_put [f] vy 1 * 7.69901118419740425e-03 DPY )
    ( slice_put [f] vz 1 * -6.90460016972063023e-05 DPY )
    ( slice_put [f] mass 1 * 9.54791938424326609e-04 SOLAR_MASS )

    // saturn
    ( slice_put [f] x 2 8.34336671824457987e+00 )
    ( slice_put [f] y 2 4.12479856412430479e+00 )
    ( slice_put [f] z 2 -4.03523417114321381e-01 )
    ( slice_put [f] vx 2 * -2.76742510726862411e-03 DPY )
    ( slice_put [f] vy 2 * 4.99852801234917238e-03 DPY )
    ( slice_put [f] vz 2 * 2.30417297573763929e-05 DPY )
    ( slice_put [f] mass 2 * 2.85885980666130812e-04 SOLAR_MASS )

    // uranus
    ( slice_put [f] x 3 1.28943695621391310e+01 )
    ( slice_put [f] y 3 -1.51111514016986312e+01 )
    ( slice_put [f] z 3 -2.23307578892655734e-01 )
    ( slice_put [f] vx 3 * 2.96460137564761618e-03 DPY )
    ( slice_put [f] vy 3 * 2.37847173959480950e-03 DPY )
    ( slice_put [f] vz 3 * -2.96589568540237556e-05 DPY )
    ( slice_put [f] mass 3 * 4.36624404335156298e-05 SOLAR_MASS )

    // neptune
    ( slice_put [f] x 4 1.53796971148509165e+01 )
    ( slice_put [f] y 4 -2.59193146099879641e+01 )
    ( slice_put [f] z 4 1.79258772950371181e-01 )
    ( slice_put [f] vx 4 * 2.68067772490389322e-03 DPY )
    ( slice_put [f] vy 4 * 1.62824170038242295e-03 DPY )
    ( slice_put [f] vz 4 * -9.51592254519715870e-05 DPY )
    ( slice_put [f] mass 4 * 5.15138902046611451e-05 SOLAR_MASS )

    // ── offset_momentum ────────────────────────────────────────
    // Put the system in the barycentric frame: without this the Sun
    // drifts and the energy is not the conserved quantity the checksum
    // assumes.
    : ~ f px 0.0
    : ~ f py 0.0
    : ~ f pz 0.0
    : ~ i bi 0
    ~ < bi 5 {
        = px + px * ( slice_at [f] vx bi ) ( slice_at [f] mass bi )
        = py + py * ( slice_at [f] vy bi ) ( slice_at [f] mass bi )
        = pz + pz * ( slice_at [f] vz bi ) ( slice_at [f] mass bi )
        = bi + bi 1
    }
    ( slice_put [f] vx 0 / ~ px SOLAR_MASS )
    ( slice_put [f] vy 0 / ~ py SOLAR_MASS )
    ( slice_put [f] vz 0 / ~ pz SOLAR_MASS )

    // ── advance × STEPS ────────────────────────────────────────
    : ~ i s 0
    ~ < s STEPS {
        = bi 0
        ~ < bi 5 {
            : ~ i bj + bi 1
            ~ < bj 5 {
                : f dx - ( slice_at [f] x bi ) ( slice_at [f] x bj )
                : f dy - ( slice_at [f] y bi ) ( slice_at [f] y bj )
                : f dz - ( slice_at [f] z bi ) ( slice_at [f] z bj )
                : f d2 + + * dx dx * dy dy * dz dz
                : f mag / DT * d2 ( sqrt d2 )
                : f mi * ( slice_at [f] mass bi ) mag
                : f mj * ( slice_at [f] mass bj ) mag
                ( slice_put [f] vx bi - ( slice_at [f] vx bi ) * dx mj )
                ( slice_put [f] vy bi - ( slice_at [f] vy bi ) * dy mj )
                ( slice_put [f] vz bi - ( slice_at [f] vz bi ) * dz mj )
                ( slice_put [f] vx bj + ( slice_at [f] vx bj ) * dx mi )
                ( slice_put [f] vy bj + ( slice_at [f] vy bj ) * dy mi )
                ( slice_put [f] vz bj + ( slice_at [f] vz bj ) * dz mi )
                = bj + bj 1
            }
            = bi + bi 1
        }
        = bi 0
        ~ < bi 5 {
            ( slice_put [f] x bi + ( slice_at [f] x bi ) * DT ( slice_at [f] vx bi ) )
            ( slice_put [f] y bi + ( slice_at [f] y bi ) * DT ( slice_at [f] vy bi ) )
            ( slice_put [f] z bi + ( slice_at [f] z bi ) * DT ( slice_at [f] vz bi ) )
            = bi + bi 1
        }
        = s + s 1
    }

    // ── energy ─────────────────────────────────────────────────
    : ~ f e 0.0
    = bi 0
    ~ < bi 5 {
        : f v2 + + * ( slice_at [f] vx bi ) ( slice_at [f] vx bi ) * ( slice_at [f] vy bi ) ( slice_at [f] vy bi ) * ( slice_at [f] vz bi ) ( slice_at [f] vz bi )
        = e + e * * 0.5 ( slice_at [f] mass bi ) v2
        : ~ i bj + bi 1
        ~ < bj 5 {
            : f dx - ( slice_at [f] x bi ) ( slice_at [f] x bj )
            : f dy - ( slice_at [f] y bi ) ( slice_at [f] y bj )
            : f dz - ( slice_at [f] z bi ) ( slice_at [f] z bj )
            : f d2 + + * dx dx * dy dy * dz dz
            = e - e / * ( slice_at [f] mass bi ) ( slice_at [f] mass bj ) ( sqrt d2 )
            = bj + bj 1
        }
        = bi + bi 1
    }

    // The sign bit is masked off, so the peers without an unsigned 64-bit
    // type print the same decimal.
    : i bits ( f64_to_bits e )
    ( nurl_println_int & bits 9223372036854775807 )
    ^ 0
}
