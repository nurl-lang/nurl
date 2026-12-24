;; A loop bound kept in memory and read through a borrowed register
;; (rjit.nu, rj_cache), compared with a sum whose own register was free only
;; until that compare. Shrunk from tests/fuzz_prog.py seed 104701.
(module
  (type (;0;) (func (param i64 i64 i32 i64 i64 i32)))
  (type (;1;) (func (param i32 i64 i64)))
  (type (;2;) (func (param i32 i64 i64 i64 i64) (result i32)))
  (type (;3;) (func (result i64)))
  (memory (;0;) 1)
  (global (;0;) (mut i32) i32.const 1)
  (global (;1;) (mut i64) i64.const 0)
  (export "run" (func 3))
  (func (;0;) (type 0) (param i64 i64 i32 i64 i64 i32))
  (func (;1;) (type 1) (param i32 i64 i64))
  (func (;2;) (type 2) (param i32 i64 i64 i64 i64) (result i32)
    (local i32 i64 i32 i32 i32 i32 i32 i64 i64 i64 i32 i64)
    i64.const 16
    local.set 6
    block ;; label = @1
      loop ;; label = @2
        local.get 5
        i32.const 0
        local.get 5
        select
        local.set 15
        i32.const 0
        i64.const 0
        i64.store offset=1
        local.get 10
        i32.const 0
        local.get 9
        select
        local.get 0
        i32.const 1
        i32.shr_u
        local.get 9
        select
        global.set 0
        i32.const -537618933
        i32.const 1
        i32.add
        local.tee 7
        local.get 10
        i32.ge_s
        br_if 1 (;@1;)
        local.get 1
        i64.const 8
        i64.add
        local.tee 1
        local.get 6
        i64.ne
        br_if 0 (;@2;)
      end
    end
    local.get 0
    local.get 0
    local.get 0
    memory.fill
    local.get 7
    i32.const -1
    local.get 9
    select
    local.set 9
    local.get 1
    local.get 5
    i64.extend_i32_s
    i64.xor
    i64.const 0
    i64.xor
    i64.const 1
    i64.mul
    local.get 12
    i64.xor
    i64.const 1
    i64.mul
    local.get 13
    i64.xor
    i64.const 1
    i64.mul
    local.get 14
    i64.xor
    i64.const 1
    i64.mul
    local.get 15
    i64.extend_i32_s
    i64.xor
    i64.const 1
    i64.mul
    local.get 16
    i64.xor
    global.set 1
    local.get 10
  )
  (func (;3;) (type 3) (result i64)
    (local i32)
    i64.const 1
    i64.const 4294967296
    i32.const 683797742
    i64.const 10
    i64.const 0
    i32.const -8
    call 0
    i64.const 1
    i64.const -6182712388326136388
    i32.const 1
    i64.const 0
    i64.const 0
    i32.const 0
    call 0
    global.get 1
    global.set 1
    i32.const 3
    i64.const 1
    i64.const 0
    call 1
    i32.const 3
    i64.const -2
    i64.const 1
    call 1
    i32.const 8
    i64.const 0
    i64.const 3087196345666910589
    i64.const 0
    i64.const 31
    call 2
    i64.extend_i32_s
    global.get 1
    i64.add
    global.set 1
    global.get 1
    global.set 1
    i64.const 1
    global.get 1
    i64.add
    global.set 1
    block ;; label = @1
      block ;; label = @2
        global.get 1
        global.set 1
        local.get 0
        br_if 0 (;@2;)
        br 1 (;@1;)
      end
      loop ;; label = @2
        local.get 0
        br_if 0 (;@2;)
      end
    end
    global.get 1
  )
)
