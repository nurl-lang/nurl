;; A memory.copy or memory.fill that runs over the memory's end writes nothing.
(module
  (memory 1)
  (func (export "init") (local i32)
    (loop
      (i32.store8 offset=65408 (local.get 0) (i32.mul (i32.add (local.get 0) (i32.const 3)) (i32.const 41)))
      (local.set 0 (i32.add (local.get 0) (i32.const 1)))
      (br_if 0 (i32.lt_u (local.get 0) (i32.const 128)))))
  (func (export "copy") (param i32)  ;; n bytes, the last one past the end
    (memory.copy (i32.sub (i32.const 65537) (local.get 0)) (i32.const 0) (local.get 0)))
  (func (export "from") (param i32)
    (memory.copy (i32.const 65408) (i32.sub (i32.const 65537) (local.get 0)) (local.get 0)))
  (func (export "fill") (param i32)
    (memory.fill (i32.sub (i32.const 65537) (local.get 0)) (i32.const 0) (local.get 0)))
  (func (export "sum") (result i64) (local i64 i32)
    (loop
      (local.set 0 (i64.add (i64.mul (local.get 0) (i64.const 6364136223846793005)) (i64.load offset=65408 (local.get 1))))
      (local.set 1 (i32.add (local.get 1) (i32.const 8)))
      (br_if 0 (i32.lt_u (local.get 1) (i32.const 128))))
    (local.get 0)))
