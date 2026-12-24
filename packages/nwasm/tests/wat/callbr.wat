;; A call's result that nothing but a branch's move reads: the block's value,
;; moved down past what else is on the stack.
(module
  (func $g (param i64) (result i64)
    (if (i64.gt_s (local.get 0) (i64.const 100)) (then (return (i64.const -3))))
    (i64.mul (local.get 0) (i64.const 7)))
  (func (export "run") (param i64) (result i64)
    (i64.add (local.get 0)
      (block $b (result i64)
        (i64.mul (local.get 0) (local.get 0))
        (call $g (i64.add (local.get 0) (i64.const 1)))
        (br $b)))
    (block $c (result i64)
      (i64.mul (local.get 0) (i64.const 5))
      (call $g (local.get 0))
      (br_if $c (i64.eqz (local.get 0)))
      i64.sub)
    i64.xor))
