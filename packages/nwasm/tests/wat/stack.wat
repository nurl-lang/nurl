;; Recursion with no end, by functions whose frames are small beside what
;; their entries push on the host's stack: every export must trap with
;; "call stack exhausted" (tests/stack_test.nu).
(module
  (memory 1)
  (table 2 funcref)
  (elem (i32.const 0) $ind0 $ind5)
  (type $t0 (func))
  (type $t5 (func (param i64 i64 i64 i64 i64) (result i64)))
  ;; nothing in the frame at all
  (func $none call $none call $none)
  (func $even call $odd call $odd)
  (func $odd call $even call $even)
  ;; five values across the call: every callee-saved register pushed
  (func $five (type $t5)
    local.get 0 local.get 1 local.get 2 local.get 3 local.get 4 call $five
    local.get 0 i64.add local.get 1 i64.add local.get 2 i64.add local.get 3 i64.add local.get 4 i64.add)
  ;; through the table
  (func $ind0 (type $t0) i32.const 0 call_indirect (type $t0) i32.const 0 call_indirect (type $t0))
  (func $ind5 (type $t5)
    local.get 0 local.get 1 local.get 2 local.get 3 local.get 4 i32.const 1 call_indirect (type $t5)
    local.get 0 i64.add local.get 1 i64.add local.get 2 i64.add local.get 3 i64.add local.get 4 i64.add)
  ;; with a call-out to the host in every frame
  (func $grow (drop (memory.grow (i32.const 0))) call $grow call $grow)
  ;; ends: 100 000 frames deep, and the way back
  (func $down (param i64) (result i64)
    local.get 0 i64.eqz if (result i64) i64.const 0 else
      local.get 0 i64.const 1 i64.sub call $down local.get 0 i64.add end)
  (func (export "none") call $none)
  (func (export "mutual") call $even)
  (func (export "ind0") call $ind0)
  (func (export "grow") call $grow)
  (func (export "five") i64.const 1 i64.const 2 i64.const 3 i64.const 4 i64.const 5 call $five drop)
  (func (export "ind5") i64.const 1 i64.const 2 i64.const 3 i64.const 4 i64.const 5 call $ind5 drop)
  (func (export "down") (result i64) i64.const 30000 call $down))
