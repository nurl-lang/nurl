;; A random program (tests/fuzz_prog.py) made small: see wasm_lastread in
;; semantics_test.nu.
(module
  (type (;0;) (func (param i64 i64) (result i64)))
  (type (;1;) (func (param i32) (result i64)))
  (type (;2;) (func (param i64 i32) (result i64)))
  (type (;3;) (func (param i32 i64) (result i32)))
  (type (;4;) (func (param i64) (result i64)))
  (type (;5;) (func (result i64)))
  (table (;0;) 6 funcref)
  (memory (;0;) 1)
  (global (;0;) (mut i32) i32.const 1)
  (global (;1;) (mut i64) i64.const 0)
  (global (;2;) (mut i64) i64.const 1)
  (global (;3;) (mut i64) i64.const 0)
  (global (;4;) (mut i64) i64.const 0)
  (export "run" (func 5))
  (elem (;0;) (i32.const 0) func 0 1 2 3 4)
  (func (;0;) (type 0) (param i64 i64) (result i64)
    unreachable
  )
  (func (;1;) (type 1) (param i32) (result i64)
    i64.const 0
  )
  (func (;2;) (type 2) (param i64 i32) (result i64)
    (local i32 i32 i32 i64 i32 i32 i64 i64 i32 i32 i32 i64)
    i32.const 28
    local.set 1
    local.get 12
    i32.load
    local.get 3
    local.get 6
    local.get 7
    local.get 13
    i64.eqz
    i32.eqz
    select
    i32.add
    i32.and
    global.get 0
    i32.const 1
    i32.shr_s
    local.get 12
    if (result i32) ;; label = @1
      local.get 6
      local.get 2
      local.get 1
      select
    else
      local.get 7
      i32.const 60
      i32.and
      i32.load offset=16
    end
    local.get 4
    select
    i32.mul
    local.set 6
    local.get 11
    local.get 3
    local.set 11
    local.get 12
    local.set 6
    nop
    local.set 3
    block ;; label = @1
      loop ;; label = @2
        local.get 2
        local.set 6
        local.get 6
        i32.const 1
        i32.add
        local.set 6
        i32.const 0
        local.get 9
        i64.store offset=8
        local.get 6
        local.get 5
        local.set 8
        local.get 8
        local.get 8
        i64.or
        i64.store16
        i32.const 3
        local.set 2
        local.get 12
        i32.const 10
        i32.add
        local.tee 11
        local.get 2
        i32.lt_s
        if ;; label = @3
          local.get 12
          local.get 12
          call_indirect (type 1)
          local.get 1
          i32.const 32752
          i32.and
          global.get 0
          i32.const 1020
          i32.and
          i32.add
          i64.load16_s
          i64.shl
          global.set 1
        end
        local.get 4
        local.get 4
        i32.store8 offset=8
        block ;; label = @3
          block ;; label = @4
            block ;; label = @5
              i64.const 0
              local.set 0
              nop
              local.get 2
              local.tee 2
              br_if 0 (;@5;)
              br 1 (;@4;)
            end
            block ;; label = @5
              block ;; label = @6
                i64.const 0
                i64.const 255
                i64.and
                i64.const 8
                i64.shl
                i64.const 0
                i64.const 255
                i64.and
                i64.or
                local.set 0
                i32.const 0
                local.set 7
                local.get 2
                i32.const -1
                i32.add
                local.tee 2
                br_if 0 (;@6;)
                br 1 (;@5;)
              end
              loop ;; label = @6
                i64.const 1
                i64.const 8
                i64.shl
                i64.const 0
                i64.const 8
                i64.shr_u
                i64.const 255
                i64.and
                i64.or
                local.set 0
                i32.const 0
                local.set 7
                local.get 2
                i32.const -1
                i32.add
                local.tee 2
                br_if 0 (;@6;)
              end
            end
          end
        end
        local.get 8
        local.get 9
        i64.add
        local.get 13
        i64.lt_s
        br_if 1 (;@1;)
        local.get 11
        local.get 8
        local.set 13
        local.get 13
        i64.store
        local.get 1
        i32.const -4
        i32.add
        local.tee 1
        i32.eqz
        i32.eqz
        br_if 0 (;@2;)
      end
    end
    local.get 1
    local.get 3
    i32.store16
    i32.const 1746667029
    i32.const 4095
    i32.and
    local.get 8
    i64.const 31
    i64.eq
    i32.const 1
    call_indirect (type 1)
    i64.store16 offset=16
    local.get 0
    local.get 13
    i64.mul
    local.get 1
    local.get 11
    i32.eq
    if (result i64) ;; label = @1
      local.get 9
    else
      local.get 8
    end
    i64.rotr
    local.get 0
    i64.sub
    local.set 5
    block ;; label = @1
      loop ;; label = @2
        local.get 1
        i32.const 0
        i32.shr_s
        local.set 6
        nop
        local.get 11
        local.set 2
        local.get 12
        local.set 11
        local.get 5
        local.set 0
        i32.const 0
        local.set 11
        block ;; label = @3
          loop ;; label = @4
            local.get 4
            local.get 4
            i32.le_u
            local.get 12
            i32.le_u
            if (result i32) ;; label = @5
              i32.const 1
            else
              local.get 4
            end
            local.set 7
            local.get 7
            local.get 12
            i32.const 1
            local.get 4
            local.set 12
            local.get 1
            local.set 6
            nop
            local.set 1
            local.set 4
            local.set 10
            local.get 12
            local.get 1
            i32.add
            i32.const -1192483767
            i32.or
            local.get 2
            i32.eqz
            i32.eqz
            local.get 0
            i64.const 65280
            i64.and
            i64.const 8
            i64.shr_u
            local.get 0
            i64.const 255
            i64.and
            i64.const 8
            i64.shl
            i64.add
            i32.wrap_i64
            local.get 8
            local.get 8
            i64.gt_s
            i32.add
            i32.mul
            i32.xor
            local.set 4
            local.get 11
            local.get 2
            i32.const 24
            i32.shr_u
            local.get 2
            i32.const 8
            i32.shr_u
            i32.const 65280
            i32.and
            i32.or
            local.get 2
            i32.const 65280
            i32.and
            i32.const 8
            i32.shl
            i32.add
            local.get 2
            i32.const 24
            i32.shl
            i32.xor
            local.tee 6
            local.get 4
            local.get 3
            local.get 5
            i64.eqz
            select
            i32.const 1
            i32.and
            select
            local.set 10
            local.get 8
            local.set 5
            local.get 11
            i32.const 4
            i32.add
            local.tee 11
            i32.const 28
            i32.ne
            br_if 0 (;@4;)
          end
        end
        i64.const 2
        i64.const 2
        i64.ne
        br_if 0 (;@2;)
      end
    end
    local.get 8
    global.set 3
    local.get 4
    local.set 7
    local.get 13
    local.set 9
    local.get 5
    i32.wrap_i64
    local.set 2
    local.get 0
    local.get 0
    local.get 0
    i64.mul
    i64.mul
    i64.const 6364136223846793005
    i64.mul
    local.get 4
    i64.extend_i32_s
    i64.xor
    i64.const 6364136223846793005
    i64.mul
    local.get 5
    i64.xor
    i64.const 6364136223846793005
    i64.mul
    local.get 6
    i64.extend_i32_s
    i64.xor
    i64.const 6364136223846793005
    i64.mul
    local.get 7
    i64.extend_i32_s
    i64.xor
    i64.const -2802076004281099662
    i64.mul
    local.get 8
    i64.xor
    i64.const -2802076004281099662
    i64.mul
    local.get 9
    i64.xor
    i64.const -3583256451413164295
    i64.mul
    local.get 10
    i64.extend_i32_s
    i64.xor
    i64.const 6364136223846793005
    i64.mul
    local.get 11
    i64.extend_i32_s
    i64.xor
    i64.const 6364136223846793005
    i64.mul
    local.get 12
    i64.extend_i32_s
    i64.xor
    i64.const 6364136223846793005
    i64.mul
    local.get 13
    i64.xor
    global.set 4
    local.get 9
    global.get 2
    i64.add
    i64.const 1
    i64.rem_s
    local.get 5
    i64.const 1527976685412656770
    i64.or
    i64.const 9223372036854775807
    i64.and
    i64.div_u
  )
  (func (;3;) (type 3) (param i32 i64) (result i32)
    unreachable
  )
  (func (;4;) (type 4) (param i64) (result i64)
    unreachable
  )
  (func (;5;) (type 5) (result i64)
    (local i32)
    global.get 4
    global.set 4
    i64.const 0
    global.set 4
    global.get 4
    global.set 4
    global.get 4
    global.set 4
    i64.const 1
    global.set 4
    i64.const 1
    i32.const 1
    call 2
    global.get 4
    i64.add
    global.set 4
    global.get 4
    global.set 4
    global.get 4
    global.set 4
    global.get 4
    global.set 4
    global.get 4
    global.set 4
    global.get 4
    global.set 4
    global.get 4
    global.set 4
    global.get 4
    global.set 4
    block ;; label = @1
      block ;; label = @2
        global.get 4
        global.set 4
        local.get 0
        br_if 0 (;@2;)
        br 1 (;@1;)
      end
      block ;; label = @2
        block ;; label = @3
          i64.const 1
          global.set 4
          i32.const 0
          br_if 0 (;@3;)
          br 1 (;@2;)
        end
        loop ;; label = @3
          i64.const 0
          global.set 4
          i32.const 0
          br_if 0 (;@3;)
        end
      end
    end
    global.get 4
  )
)
