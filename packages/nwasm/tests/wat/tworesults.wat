(module
  (type (;0;) (func (param f64 i64 i32 i32 f32 i32 f64 i64) (result f32)))
  (type (;1;) (func (param i32 i64 i64 i64 i64)))
  (type (;2;) (func (result i64)))
  (memory (;0;) 1)
  (global (;0;) (mut i64) i64.const 1)
  (global (;1;) (mut i64) i64.const 0)
  (export "run" (func 2))
  (func (;0;) (type 1) (param i32 i64 i64 i64 i64)
    (local i64)
    local.get 0
    local.get 4
    local.get 1
    i64.mul
    local.get 2
    local.get 3
    i64.mul
    i64.add
    local.get 3
    i64.const 32
    i64.shr_u
    local.tee 2
    local.get 1
    i64.const 32
    i64.shr_u
    local.tee 4
    i64.mul
    i64.add
    local.get 3
    i64.const 4294967295
    i64.and
    local.tee 3
    local.get 1
    i64.const 4294967295
    i64.and
    local.tee 1
    i64.mul
    local.tee 5
    i64.const 32
    i64.shr_u
    local.get 3
    local.get 4
    i64.mul
    i64.add
    local.tee 3
    i64.const 32
    i64.shr_u
    i64.add
    local.get 3
    i64.const 4294967295
    i64.and
    local.get 2
    local.get 1
    i64.mul
    i64.add
    local.tee 1
    i64.const 32
    i64.shr_u
    i64.add
    i64.store offset=8
    local.get 0
    local.get 1
    i64.const 32
    i64.shl
    local.get 5
    i64.const 4294967295
    i64.and
    i64.or
    i64.store
  )
  (func (;1;) (type 0) (param f64 i64 i32 i32 f32 i32 f64 i64) (result f32)
    (local i32 f32 i32 i64 i64 i32 f64 i64 f32 i32 i32 i32 i64 f32 f64 i64 f32 i32 i64 f64 f64 f32 f32 f32 i64 i64 i64 f32 f32 i32)
    local.get 23
    local.set 12
    local.get 12
    local.set 23
    local.get 3
    local.get 7
    i64.store offset=100
    local.get 3
    local.get 5
    i32.store offset=40
    nop
    i32.const 0
    global.get 0
    i64.const 0
    local.get 1
    i64.const 0
    call 0
    local.get 20
    i64.const 0
    i64.mul
    local.set 20
    local.get 33
    local.set 33
    local.get 33
    local.set 33
    i64.const 0
    local.set 33
    local.get 12
    local.set 23
    local.get 23
    local.set 32
    local.get 3
    local.get 33
    i64.const 0
    local.get 12
    i64.const 0
    call 0
    local.get 3
    local.get 33
    local.get 33
    local.get 33
    local.get 33
    call 0
    local.get 32
    local.set 32
    local.get 3
    local.get 26
    i64.store8 offset=56
    local.get 3
    local.get 32
    i64.const 0
    local.get 1
    i64.const 0
    call 0
    local.get 3
    local.get 1
    i64.store offset=56
    block ;; label = @1
      block ;; label = @2
        block ;; label = @3
          local.get 8
          br_if 2 (;@1;)
          i32.const 1
          local.set 10
          i64.const 0
          local.set 11
          local.get 10
          local.get 15
          local.get 15
          local.get 15
          local.get 15
          call 0
          local.get 10
          local.get 34
          local.get 34
          local.get 34
          local.get 34
          call 0
          local.get 7
          local.set 26
          local.get 7
          local.set 33
          local.get 20
          local.set 20
          local.get 34
          local.set 34
          local.get 10
          local.get 1
          i64.const 1
          local.get 11
          local.get 7
          call 0
          i64.const 0
          local.set 23
          local.get 20
          local.set 20
          local.get 10
          local.get 15
          i64.const 0
          local.get 15
          local.get 15
          call 0
          local.get 10
          i64.const 0
          i64.const 0
          local.get 34
          i64.const 0
          call 0
          nop
          br 0 (;@3;)
          br 1 (;@2;)
        end
        loop ;; label = @3
          local.get 8
          br_if 2 (;@1;)
          local.get 10
          local.get 15
          local.get 15
          local.get 15
          local.get 15
          call 0
          local.get 10
          local.get 34
          i64.const 0
          i64.const 0
          i64.const 0
          call 0
          local.get 7
          local.set 26
          i64.const 0
          local.set 33
          local.get 1
          local.set 1
          local.get 20
          local.set 20
          local.get 34
          local.set 34
          local.get 10
          local.get 1
          local.get 1
          local.get 1
          local.get 1
          call 0
          local.get 7
          local.set 23
          local.get 20
          local.set 20
          i32.const 0
          local.get 32
          i64.const 0
          local.get 23
          i64.const 0
          call 0
          local.get 10
          local.get 34
          local.get 34
          local.get 34
          local.get 34
          call 0
          nop
          local.get 8
          i32.const 1
          i32.add
          local.set 8
          br 0 (;@3;)
        end
      end
    end
    i64.const 1
    local.set 20
    local.get 2
    local.get 12
    local.get 12
    local.get 12
    local.get 12
    call 0
    local.get 2
    i64.const 1
    i64.const 0
    local.get 26
    i64.const 0
    call 0
    local.get 15
    local.set 15
    local.get 1
    local.set 34
    local.get 2
    local.get 32
    i64.const 0
    i64.const 0
    i64.const 0
    call 0
    local.get 7
    local.set 12
    i64.const -1335380558583950707
    local.set 20
    local.get 26
    local.set 26
    i32.const 1
    if ;; label = @1
      local.get 20
      local.set 7
      local.get 3
      local.get 32
      i64.store8 offset=72
      local.get 34
      local.set 32
      local.get 11
      local.set 15
      local.get 15
      local.set 33
      local.get 20
      local.set 26
      local.get 1
      local.set 26
      local.get 3
      local.get 12
      local.get 12
      local.get 12
      local.get 12
      call 0
      local.get 20
      local.set 32
      local.get 20
      local.set 11
      i32.const 0
      local.set 3
      i32.const 4
      local.set 25
      block ;; label = @2
        loop ;; label = @3
          local.get 19
          local.set 19
          local.get 7
          local.get 32
          i64.add
          local.set 34
          local.get 26
          local.get 15
          i64.add
          local.set 1
          local.get 1
          local.set 12
          i32.const 0
          local.set 10
          local.get 10
          local.get 34
          i64.store offset=32
          local.get 26
          local.set 26
          i32.const 64
          local.get 32
          i64.const 0
          i64.const 1
          local.get 12
          call 0
          local.get 33
          local.get 7
          i64.add
          local.set 15
          local.get 15
          local.set 11
          local.get 10
          local.get 26
          i64.store8 offset=36
          i64.const 1
          local.set 23
          local.get 10
          global.get 0
          i64.store8 offset=64
          local.get 7
          local.get 7
          i64.sub
          local.set 7
          local.get 7
          local.set 20
          local.get 1
          local.set 32
          local.get 2
          local.set 8
          local.get 15
          local.set 15
          local.get 8
          local.get 23
          i64.const 0
          local.get 11
          i64.const 0
          call 0
          local.get 26
          local.set 26
          local.get 8
          local.get 32
          i64.store8 offset=72
          local.get 8
          i32.const 1
          i32.store
          i32.const 48
          i64.const 0
          local.get 15
          local.get 1
          i64.const 1
          call 0
          local.get 34
          local.get 7
          i64.add
          local.set 23
          local.get 11
          local.set 7
          local.get 20
          local.set 20
          local.get 12
          local.set 1
          local.get 1
          local.set 32
          local.get 23
          local.set 23
          local.get 1
          local.set 7
          local.get 7
          local.set 7
          nop
          local.get 17
          i64.load
          local.get 1
          local.get 32
          local.get 3
          select
          i64.add
          i32.const 1
          if (result i64) ;; label = @4
            local.get 20
          else
            local.get 19
            i64.load16_u offset=16
          end
          i64.xor
          i64.const 1
          i64.const 0
          local.get 33
          i64.add
          local.get 11
          i64.ge_s
          select
          local.set 26
          local.get 3
          i32.const 1
          i32.add
          local.tee 3
          local.get 25
          i32.lt_s
          br_if 0 (;@3;)
        end
      end
    else
      i32.const 2
      local.set 13
      block ;; label = @2
        loop ;; label = @3
          i32.const 0
          if ;; label = @4
            local.get 2
            local.get 7
            local.get 7
            local.get 7
            local.get 7
            call 0
            local.get 1
            local.set 1
            local.get 15
            local.set 15
            i64.const -7211068875499093649
            local.set 23
            local.get 7
            local.set 26
            local.get 7
            local.set 33
          else
          end
          local.get 2
          local.set 37
          local.get 37
          local.get 7
          local.get 7
          local.get 7
          local.get 7
          call 0
          i64.const 1
          local.set 15
          local.get 12
          local.set 32
          local.get 1
          local.set 32
          local.get 13
          br_if 0 (;@3;)
        end
      end
      block (result i64) ;; label = @2
        block (result i64) ;; label = @3
          block (result i64) ;; label = @4
            local.get 11
            local.get 8
            br_table 0 (;@4;) 1 (;@3;) 2 (;@2;) 0 (;@4;)
          end
          local.set 20
          i32.const 1
          f64.convert_i32_u
          f32.demote_f64
          local.set 31
          local.get 12
        end
        local.set 7
        i32.const 0
        if (result i32) ;; label = @3
          local.get 19
        else
          local.get 17
        end
        i32.const 1
        i32.mul
        local.set 8
        local.get 12
      end
      local.set 33
    end
    local.get 23
    local.set 15
    local.get 20
    local.set 20
    local.get 12
    f32.convert_i64_u
  )
  (func (;2;) (type 2) (result i64)
    (local i32)
    f64.const 0x0p+0 (;=0;)
    i64.const 0
    i32.const 1
    i32.const 0
    f32.const 0x1.83b98p-87 (;=0.000000000000000000000000009787545;)
    i32.const 0
    f64.const 0x1.9270378faf10dp-962 (;=0.000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000040327710175514164;)
    i64.const 1
    call 1
    i32.reinterpret_f32
    i64.extend_i32_u
    i64.const 0
    i64.add
    global.set 1
    loop ;; label = @1
      local.get 0
      br_if 0 (;@1;)
    end
    global.get 1
  )
)
