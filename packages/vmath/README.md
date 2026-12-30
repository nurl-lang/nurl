# vmath

The mathematics of 3-D graphics: vectors, quaternions, affine transforms,
boxes, colour, curves and seeded noise. Everything is a plain value of `f`; there
is nothing to open or close.

**Requires:** NURL 0.107.0 or later. No dependencies.

```toml
[dependencies]
vmath = "^0.1"
```

```nurl
$ `stdlib/core/io.nu`
$ `deps/vmath/src/vmath.nu`

@ main → i {
    : Aff cam ( aff_look ( v3 0.0 2.0 9.0 ) ( v3_zero ) ( v3 0.0 1.0 0.0 ) )
    : V3 ahead ( aff_dir cam ( v3 0.0 0.0 -1.0 ) )
    : f hill ( fbm3 42 ( v3 1.5 0.0 2.5 ) 6 2.0 0.5 )
    ( nurl_println ? < . ahead z 0.0 `looks towards the origin` `looks away` )
    ^ 0
}
```

The frame is glTF's: right-handed, +Y up, a camera looks along -Z. A quaternion is
x y z w. An `Aff` is four columns: where the three axes go, and the origin.

| file | what is in it |
|---|---|
| `src/vec.nu` | `V2`, `V3` (`v3_add`, `v3_dot`, `v3_cross`, `v3_unit_or`, `v3_basis_x` …), `Quat` (`quat_axis`, `quat_mul`, `quat_slerp`, `quat_between` …), `Aff` (`aff_trs`, `aff_mul`, `aff_inverse`, `aff_point`, `aff_dir`, `aff_normal`, `aff_look`, `aff_split`), `Box3`, and `f_min`, `f_max`, `f_clamp`, `f_lerp`, `f_smoothstep` |
| `src/noise.nu` | `noise3`, `fbm3`, `ridge3`, `cell3`, `curl3`, and random numbers by index: `rand_u01`, `hash3` |
| `src/color.nu` | `rgb_hex`, `srgb_to_linear`, `linear_to_srgb`, `luminance`, `blackbody` |
| `src/curve.nu` | easing, `hermite`, and `Track1` / `Track3`: a value over time, smooth through its keys |

`src/vmath.nu` imports all four. Noise and random numbers use only operations
that IEEE 754 defines to the last bit, so a seed gives the same world everywhere.

`./tests/vmath_test.sh` runs the checks.
