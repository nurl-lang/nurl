;; Bytes put together in another order by hand, as compilers write it: the
;; middle end (src/mid.nu, mid_swap) makes a bswap of the reversed ones.
(module
  ;; LLVM's bswap of an i64
  (func (export "be64") (param i64) (result i64)
    (i64.or (i64.or (i64.or (i64.shl (local.get 0) (i64.const 56))
                            (i64.shl (i64.and (local.get 0) (i64.const 65280)) (i64.const 40)))
                    (i64.or (i64.shl (i64.and (local.get 0) (i64.const 16711680)) (i64.const 24))
                            (i64.shl (i64.and (local.get 0) (i64.const 4278190080)) (i64.const 8))))
            (i64.or (i64.or (i64.and (i64.shr_u (local.get 0) (i64.const 8)) (i64.const 4278190080))
                            (i64.and (i64.shr_u (local.get 0) (i64.const 24)) (i64.const 16711680)))
                    (i64.or (i64.and (i64.shr_u (local.get 0) (i64.const 40)) (i64.const 65280))
                            (i64.shr_u (local.get 0) (i64.const 56))))))
  ;; two rotates and two masks; the result is a signed i32
  (func (export "be32") (param i64) (result i64) (local i32)
    (local.set 1 (i32.wrap_i64 (local.get 0)))
    (i64.extend_i32_s
      (i32.or (i32.and (i32.rotl (local.get 1) (i32.const 8)) (i32.const 16711935))
              (i32.and (i32.rotr (local.get 1) (i32.const 8)) (i32.const -16711936)))))
  ;; the low two bytes, by an add
  (func (export "be16") (param i64) (result i64)
    (i64.add (i64.and (i64.shr_u (local.get 0) (i64.const 8)) (i64.const 255))
             (i64.shl (i64.and (local.get 0) (i64.const 255)) (i64.const 8))))
  ;; bytes 5..2 of an i64, as an i32
  (func (export "mid32") (param i64) (result i64)
    (i64.extend_i32_s (i32.wrap_i64
      (i64.or (i64.or (i64.and (i64.shr_u (local.get 0) (i64.const 40)) (i64.const 255))
                      (i64.and (i64.shr_u (local.get 0) (i64.const 24)) (i64.const 65280)))
              (i64.or (i64.and (i64.shr_u (local.get 0) (i64.const 8)) (i64.const 16711680))
                      (i64.and (i64.shl (local.get 0) (i64.const 8)) (i64.const 4278190080)))))))
  ;; not reversed: two bytes keep their places
  (func (export "near") (param i64) (result i64)
    (i64.or (i64.or (i64.shl (i64.and (local.get 0) (i64.const 255)) (i64.const 24))
                    (i64.and (local.get 0) (i64.const 16776960)))
            (i64.and (i64.shr_u (local.get 0) (i64.const 24)) (i64.const 255))))
  ;; reversed, but the halves come from two values of one local
  (func (export "moved") (param i64) (result i64) (local i64)
    (local.set 1 (i64.or (i64.shl (i64.and (local.get 0) (i64.const 255)) (i64.const 24))
                         (i64.shl (i64.and (local.get 0) (i64.const 65280)) (i64.const 8))))
    (local.set 0 (i64.add (local.get 0) (i64.const 65536)))
    (i64.or (local.get 1)
            (i64.or (i64.and (i64.shr_u (local.get 0) (i64.const 8)) (i64.const 65280))
                    (i64.and (i64.shr_u (local.get 0) (i64.const 24)) (i64.const 255)))))
  ;; a loop that reads the source's local again after what the swap leaves
  ;; behind was its last reader
  (func (export "loop") (param i64) (result i64) (local i64 i64)
    (local.set 1 (i64.const 5))
    (loop
      (local.set 2 (i64.or (i64.or (i64.shl (i64.and (local.get 0) (i64.const 255)) (i64.const 24))
                                   (i64.shl (i64.and (local.get 0) (i64.const 65280)) (i64.const 8)))
                           (i64.or (i64.and (i64.shr_u (local.get 0) (i64.const 8)) (i64.const 65280))
                                   (i64.and (i64.shr_u (local.get 0) (i64.const 24)) (i64.const 255)))))
      (local.set 0 (i64.add (i64.mul (local.get 2) (i64.const 31)) (local.get 1)))
      (local.set 1 (i64.sub (local.get 1) (i64.const 1)))
      (br_if 0 (i64.ne (local.get 1) (i64.const 0))))
    (local.get 0)))
