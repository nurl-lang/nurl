;; An address that is the wrap of an i64 constant above 2^31: every access is
;; out of bounds, below the memory as well as above it. Exports load, store.
(module (memory 1)
 (func $ld (param i64) (result i64) (local i32 i64)
  i64.const 0xFFFFFFF0 i32.wrap_i64 local.set 1
  loop
   local.get 2 local.get 1 i64.load i64.add local.set 2
   local.get 0 i64.const -1 i64.add local.tee 0 i64.const 0 i64.ne br_if 0
  end
  local.get 2)
 (func $st (param i64) (local i32)
  i64.const 0xFFFFFFF0 i32.wrap_i64 local.set 1
  loop
   local.get 1 local.get 0 i64.store
   local.get 0 i64.const -1 i64.add local.tee 0 i64.const 0 i64.ne br_if 0
  end)
 (func (export "load") (result i64) i64.const 5 call $ld)
 (func (export "store") i64.const 5 call $st))
