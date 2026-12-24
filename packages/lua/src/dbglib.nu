// dbglib.nu — the debug library.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/rc.nu`
$ `value.nu`
$ `vm.nu`

@ debug_lib inout Vm vm Coroutine co Fn fn i b i n → !Ret Value {
    ^ ( fail [Ret] co `not implemented` )
}
