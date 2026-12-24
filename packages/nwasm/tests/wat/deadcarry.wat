;; An addition whose carry only an unused sum takes, and behind it another sum
;; with a carry of its own: that one compares for itself.
(module
  (func $f (param $a i64) (param $b i64) (param $c i64) (param $d i64) (result i64)
    (local $s i64)
    (local.set $s (i64.add (local.get $a) (local.get $b)))
    (drop (i64.add (local.get $c) (i64.extend_i32_u (i64.lt_u (local.get $s) (local.get $a)))))
    (i64.add (local.get $s) (i64.extend_i32_u (i64.lt_u (local.get $c) (local.get $d)))))
  (func (export "run") (result i64)
    (i64.add
      (i64.mul (call $f (i64.const -1) (i64.const 2) (i64.const 7) (i64.const 5)) (i64.const 1000))
      (call $f (i64.const 1) (i64.const 2) (i64.const 5) (i64.const 7)))))
