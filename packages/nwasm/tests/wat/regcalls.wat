;; Values on the operand stack across register-argument calls, entry values
;; of a one-parameter function with two results, and a sum compared with the
;; local it was just written to, and a frameless leaf's dead sum. Every expectation from the reference wasmtime.
(module
  (func $inc (param i32) (result i32) (i32.add (local.get 0) (i32.const 1)))
  ;; eight results of a register-argument call wait on the operand stack
  ;; across the calls behind them: more than there are callee-saved registers
  (func $stack8 (export "stack8") (param i32) (result i32)
    (call $inc (local.get 0))
    (call $inc (i32.add (local.get 0) (i32.const 10)))
    (call $inc (i32.add (local.get 0) (i32.const 20)))
    (call $inc (i32.add (local.get 0) (i32.const 30)))
    (call $inc (i32.add (local.get 0) (i32.const 40)))
    (call $inc (i32.add (local.get 0) (i32.const 50)))
    (call $inc (i32.add (local.get 0) (i32.const 60)))
    (call $inc (i32.add (local.get 0) (i32.const 70)))
    i32.sub i32.const 3 i32.mul i32.sub i32.const 3 i32.mul i32.sub i32.const 3 i32.mul i32.sub
    i32.const 3 i32.mul i32.sub i32.const 3 i32.mul i32.sub i32.const 3 i32.mul i32.sub)
  ;; one parameter, two results, two locals read before they are written
  (func $two (param i32) (result i32 i64) (local f32 i64 i32)
    block
      block
        block
          local.get 0
          br_table 0 1 2 0
        end
        local.get 3
        if (result i64)
          local.get 2
        else
          local.get 2
        end
        local.set 2
      end
    end
    local.get 0
    local.get 2)
  (func (export "oneparam") (param i32) (result i64) (local i64)
    local.get 0
    call $two
    local.set 1
    i64.extend_i32_s
    local.get 1
    i64.const 1000
    i64.mul
    i64.add)
  ;; x = a + b compared with x itself: the new x, on both sides
  (func (export "selfcmp") (param i32 i32) (result i32) (local i32)
    local.get 1
    local.set 2
    block
      local.get 2
      local.get 0
      i32.add
      local.tee 2
      local.get 2
      i32.lt_s
      br_if 0
      local.get 2
      i32.const 100
      i32.add
      local.set 2
    end
    local.get 2)
  ;; a leaf without a frame whose loop condition is a sum nobody else reads:
  ;; its slot number is one the caller below keeps in memory
  (func $leaf (param i32 i32 i32) (result i32) (local i32 i32 i32)
    loop $l
      local.get 0
      i32.const 3
      i32.add
      local.set 0
      local.get 0
      local.get 1
      i32.add
      local.get 2
      i32.lt_s
      br_if $l
    end
    local.get 0)
  (func (export "deadsum") (param i32) (result i32) (local i32 i32 i32 i32 i32 i32 i32 i32 i32 i32)
    (local.set 10 (i32.mul (local.get 0) (i32.const 3)))
    (local.set 9 (i32.mul (local.get 0) (i32.const 5)))
    (local.set 8 (i32.mul (local.get 0) (i32.const 7)))
    (local.set 7 (i32.mul (local.get 0) (i32.const 11)))
    (local.set 6 (i32.mul (local.get 0) (i32.const 13)))
    (local.set 5 (i32.mul (local.get 0) (i32.const 17)))
    (local.set 4 (i32.mul (local.get 0) (i32.const 19)))
    (local.set 3 (i32.mul (local.get 0) (i32.const 23)))
    (local.set 2 (i32.mul (local.get 0) (i32.const 29)))
    (local.set 1 (i32.add (call $leaf (i32.const 1) (local.get 0) (i32.const 1000))
                          (call $leaf (i32.const 2) (local.get 0) (i32.const 900))))
    (i32.add (local.get 1) (i32.xor (local.get 10) (i32.xor (local.get 9) (i32.xor (local.get 8) (i32.xor (local.get 7)
      (i32.xor (local.get 6) (i32.xor (local.get 5) (i32.xor (local.get 4) (i32.xor (local.get 3) (local.get 2))))))))))
  )
)
