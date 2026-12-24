// src/riscv_emulator.nu — the library.
//
//   : Proc p ( proc_new ( machine_new ( machine_user_bits ) 1048576 ) ( host_input ) ( host_output ) )
//   ?? ( proc_load p file argv envp ) {
//       T _ → { : ProcEnd e ( proc_run p 1000000000 ) }
//       F err → { ( nurl_eprintln ( elf_err_text err ) ) }
//   }
//
// or without Linux: machine_new, mem_map, mem_write, reg_set, reg_pc_set,
// then machine_run, which returns why it stopped (STOP_*).

$ `run.nu`
$ `elf.nu`
$ `linux.nu`
$ `host.nu`
$ `encode.nu`
$ `disasm.nu`
