### Security

- **A number is no longer converted into a C pointer parameter in safe
  code** (AGORA-1201). An integer literal other than `0` handed to an FFI
  parameter of pointer type was already refused, but a number held in a
  binding was converted (`inttoptr`). So `: i n 5 ( nurl_println n )`
  compiled and the callee read memory at address 5. The same happened to
  a slice's length read as `. s 1` and handed to `nurl_println`. Outside
  an `unsafe` function (and the trusted standard library) such an argument
  is now refused: a number is not an address. `0` stays accepted as the
  null pointer. No in-repo code relied on the conversion
  (`tools/tree_sweep.sh`: every tracked source compiles as before). Probes
  `tools/fuzz/holes/number_held_in_a_binding_handed_to_a_c_pointer_parameter.nu`
  and `…/slice_length_read_by_number_handed_to_a_c_pointer_parameter.nu`.
