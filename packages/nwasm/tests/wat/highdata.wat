;; A data segment past 2 GiB: its offset is an unsigned number, written here
;; as the negative i32 it is encoded as. An empty one may lie at the very end.
(module
  (memory (export "memory") 40000)
  (data (i32.const -1794967296) "\2a\07")
  (data (i32.const -1673527296) "")
  (func (export "run") (param i32) (result i64)
    (i64.add
      (i64.mul (i64.load8_u (i32.const -1794967296)) (i64.const 100))
      (i64.load8_u (i32.add (i32.const -1794967296) (local.get 0))))))
