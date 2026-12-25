;; Loops that copy a byte a turn: every length from 1 to 100 at every distance
;; from -40 to 40, with an offset on either side, a counter that starts
;; elsewhere, a limit that is a constant, a loop that ends on "not equal" and
;; one whose counter is past its limit from the start; and copies that run
;; over the memory's end, which leave what was copied before.
(module
  (memory 1)
  (func $init (local i32)
    (loop
      (i32.store8 (local.get 0) (i32.mul (i32.add (local.get 0) (i32.const 7)) (i32.const 37)))
      (local.set 0 (i32.add (local.get 0) (i32.const 1)))
      (br_if 0 (i32.lt_u (local.get 0) (i32.const 512)))))
  (func $fold (param $h i64) (param $p i32) (param $n i32) (result i64)
    (loop $l
      (local.set $h (i64.add (i64.mul (local.get $h) (i64.const 6364136223846793005)) (i64.load (local.get $p))))
      (local.set $p (i32.add (local.get $p) (i32.const 8)))
      (br_if $l (i32.gt_s (local.tee $n (i32.sub (local.get $n) (i32.const 8))) (i32.const 0))))
    (local.get $h))
  (func $copy (param $d i32) (param $s i32) (param $n i32) (local $i i32)
    (loop $l
      (i32.store8 (i32.add (local.get $d) (local.get $i)) (i32.load8_u (i32.add (local.get $s) (local.get $i))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n)))))
  (func $copyoff (param $d i32) (param $s i32) (param $n i32) (param $i i32)
    (loop $l
      (i32.store8 offset=3 (i32.add (local.get $i) (local.get $d)) (i32.load8_u offset=7 (i32.add (local.get $i) (local.get $s))))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n)))))
  (func $copy77 (param $d i32) (param $s i32) (local $i i32)
    (loop $l
      (i32.store8 (i32.add (local.get $d) (local.get $i)) (i32.load8_u (i32.add (local.get $s) (local.get $i))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const 77)))))
  (func (export "run") (result i64) (local $n i32) (local $d i32) (local $h i64)
    (local.set $n (i32.const 1))
    (loop $ln
      (local.set $d (i32.const -40))
      (loop $ld
        (call $init)
        (call $copy (i32.add (i32.const 200) (local.get $d)) (i32.const 200) (local.get $n))
        (local.set $h (call $fold (local.get $h) (i32.const 0) (i32.const 512)))
        (call $copyoff (i32.add (i32.const 200) (local.get $d)) (i32.const 200) (i32.add (local.get $n) (i32.const 5)) (i32.const 5))
        (local.set $h (call $fold (local.get $h) (i32.const 0) (i32.const 512)))
        (br_if $ld (i32.le_s (local.tee $d (i32.add (local.get $d) (i32.const 1))) (i32.const 40))))
      (br_if $ln (i32.le_u (local.tee $n (i32.add (local.get $n) (i32.const 1))) (i32.const 100))))
    (call $copy77 (i32.const 300) (i32.const 10))
    (call $copy (i32.const 400) (i32.const 20) (i32.const 0))  ;; once around all the same
    (call $fold (local.get $h) (i32.const 0) (i32.const 512)))
  ;; n bytes to, or from, k bytes in front of the memory's end
  (func (export "to") (param $k i32) (result i64) (call $init) (call $copy (i32.sub (i32.const 65536) (local.get $k)) (i32.const 3) (i32.const 90)) (i64.const 0))
  (func (export "from") (param $k i32) (result i64) (call $init) (call $copy (i32.const 300) (i32.sub (i32.const 65536) (local.get $k)) (i32.const 90)) (i64.const 0))
  (func (export "sum") (result i64) (call $fold (call $fold (i64.const 1) (i32.const 0) (i32.const 512)) (i32.const 65408) (i32.const 128))))
