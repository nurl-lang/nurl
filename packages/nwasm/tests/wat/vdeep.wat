;; A vector passed down and handed back up through calls deeper than the
;; slab of frames is long: from there on the interpreter runs them. And
;; vectors that only pass through a function, which has no vector operation.
(module
  (memory 1)
  (func $down (param $a v128) (param $n i32) (param $k i64) (param $b v128) (result v128 i64)
    (local $r v128) (local $q i64)
    (if (i32.eqz (local.get $n)) (then (return (i32x4.sub (local.get $a) (local.get $b)) (local.get $k))))
    (call $down
      (i32x4.add (local.get $a) (i32x4.mul (local.get $b) (i32x4.splat (local.get $n))))
      (i32.sub (local.get $n) (i32.const 1))
      (i64.add (local.get $k) (i64.extend_i32_u (local.get $n)))
      (v128.xor (local.get $b) (i64x2.splat (local.get $k))))
    (local.set $q) (local.set $r)
    (i64x2.add (v128.xor (local.get $r) (local.get $a)) (i64x2.shl (local.get $b) (i32.const 1)))
    (i64.xor (local.get $q) (local.get $k)))
  (func (export "run") (param $n i32) (result i64) (local $r v128) (local $q i64)
    (call $down (v128.const i32x4 1 2 3 4) (local.get $n) (i64.const 5) (v128.const i64x2 0x0123456789abcdef -77))
    (local.set $q) (local.set $r)
    (i64.add (local.get $q) (i64.add (i64x2.extract_lane 0 (local.get $r)) (i64.mul (i64.const 31) (i64x2.extract_lane 1 (local.get $r))))))
  (func $vf (param i32) (result v128) (i32x4.splat (local.get 0)))
  (func $vg (param v128) (param i64) (result i64) (i64.add (i64x2.extract_lane 1 (local.get 0)) (local.get 1)))
  (func (export "pass") (param $n i32) (result i64) (local $a i64) (local $b i64) (local $i i64)
    (loop $l
      (drop (call $vf (local.get $n)))
      (local.set $a (i64.add (local.get $a) (call $vg (call $vf (local.get $n)) (local.get $a))))
      (local.set $b (i64.add (i64.mul (local.get $b) (i64.const 7)) (local.get $a)))
      (local.set $i (i64.add (local.get $i) (i64.const 3)))
      (br_if $l (local.tee $n (i32.sub (local.get $n) (i32.const 1)))))
    (i64.add (local.get $i) (i64.xor (local.get $a) (local.get $b)))))
