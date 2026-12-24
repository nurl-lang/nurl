// src/virt.nu — the board QEMU calls "virt": what is where, the device tree
// that says so, and a kernel put in place and started.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `system.nu`
$ `elf.nu`
$ `fdt.nu`
$ `uart.nu`
$ `power.nu`
$ `virtio.nu`

// where a kernel that is no ELF file goes, as firmware leaves the first two
// megabytes to itself
: i KERNEL_OFFSET 2097152

: | BootErr {
    BadKernel ElfErr
    NoRoom  // the images and the device tree do not fit in memory
}

@ boot_err_text BootErr e → s { ^ ?? e { BadKernel k → ( elf_err_text k ) NoRoom → `the machine has too little memory for the kernel` } }

// ── the device tree ─────────────────────────────────────────────

// Interrupt numbers are the PLIC's; 1 names the hart's own controller and 2
// the PLIC wherever a property points at one.
@ __tree Machine m s args i initrd i initrd_len → ( Vec u ) {
    : Fdt f ( fdt_new )
    ( fdt_begin f `` )
    ( fdt_cell f `#address-cells` 2 )
    ( fdt_cell f `#size-cells` 2 )
    ( fdt_text f `compatible` `riscv-virtio` )
    ( fdt_text f `model` `riscv-virtio,qemu` )

    ( fdt_begin f `chosen` )
    ( fdt_text f `bootargs` args )
    ( fdt_text f `stdout-path` `/soc/serial@10000000` )
    ? > initrd_len 0 {
        ( fdt_wide f `linux,initrd-start` initrd )
        : i end + initrd initrd_len
        ( fdt_wide f `linux,initrd-end` end )
    } {}
    ( fdt_end f )

    ( fdt_begin f `memory@80000000` )
    ( fdt_text f `device_type` `memory` )
    ( fdt_reg f . . m bus base . . m bus size )
    ( fdt_end f )

    ( fdt_begin f `cpus` )
    ( fdt_cell f `#address-cells` 1 )
    ( fdt_cell f `#size-cells` 0 )
    ( fdt_cell f `timebase-frequency` 10000000 )
    ( fdt_begin f `cpu@0` )
    ( fdt_text f `device_type` `cpu` )
    ( fdt_cell f `reg` 0 )
    ( fdt_text f `status` `okay` )
    ( fdt_text f `compatible` `riscv` )
    ( fdt_text f `riscv,isa` `rv64imafdc_zicntr_zicsr_zifencei_sstc_svadu` )
    ( fdt_text f `mmu-type` `riscv,sv39` )
    ( fdt_begin f `interrupt-controller` )
    ( fdt_cell f `#interrupt-cells` 1 )
    ( fdt_flag f `interrupt-controller` )
    ( fdt_text f `compatible` `riscv,cpu-intc` )
    ( fdt_cell f `phandle` 1 )
    ( fdt_end f )
    ( fdt_end f )
    ( fdt_end f )

    ( fdt_begin f `soc` )
    ( fdt_cell f `#address-cells` 2 )
    ( fdt_cell f `#size-cells` 2 )
    ( fdt_text f `compatible` `simple-bus` )
    ( fdt_flag f `ranges` )

    ( fdt_begin f `clint@2000000` )
    ( fdt_text f `compatible` `riscv,clint0` )
    ( fdt_reg f CLINT_BASE CLINT_SIZE )
    ( fdt_four f `interrupts-extended` 1 3 1 7 )
    ( fdt_end f )

    ( fdt_begin f `plic@c000000` )
    ( fdt_text f `compatible` `riscv,plic0` )
    ( fdt_reg f PLIC_BASE PLIC_SIZE )
    ( fdt_cell f `#interrupt-cells` 1 )
    ( fdt_cell f `#address-cells` 0 )
    ( fdt_flag f `interrupt-controller` )
    ( fdt_four f `interrupts-extended` 1 11 1 9 )
    ( fdt_cell f `riscv,ndev` PLIC_SOURCES )
    ( fdt_cell f `phandle` 2 )
    ( fdt_end f )

    ( fdt_begin f `serial@10000000` )
    ( fdt_text f `compatible` `ns16550a` )
    ( fdt_reg f UART_BASE UART_SIZE )
    ( fdt_cell f `clock-frequency` 3686400 )
    ( fdt_cell f `interrupts` UART_IRQ )
    ( fdt_cell f `interrupt-parent` 2 )
    ( fdt_end f )

    ( fdt_begin f `test@100000` )
    ( fdt_text f `compatible` `sifive,test0` )
    ( fdt_reg f POWER_BASE POWER_SIZE )
    ( fdt_end f )

    // every slot is in the tree; an empty one says so in its registers
    : ~ i k - VIRTIO_SLOTS 1
    ~ >= k 0 {
        : i base + VIRTIO_BASE * k VIRTIO_SIZE
        : String name ( string_from `virtio_mmio@` )
        ( string_push_str name ( string_data ( __hex base ) ) )
        ( fdt_begin f ( string_data name ) )
        ( fdt_text f `compatible` `virtio,mmio` )
        ( fdt_reg f base VIRTIO_SIZE )
        ( fdt_cell f `interrupts` + k 1 )
        ( fdt_cell f `interrupt-parent` 2 )
        ( fdt_end f )
        = k - k 1
    }
    ( fdt_end f )
    ( fdt_end f )
    ^ ( fdt_done f )
}

@ __hex i x → String {
    : String t ( string_new )
    : ~ i at 28
    ~ >= at 0 {
        : i d & >> x at 15
        ( string_push_char t ? < d 10 + 48 d + 87 d )
        = at - at 4
    }
    ^ t
}

// ── starting it ─────────────────────────────────────────────────

// The board without anything plugged in: the serial port and the power
// register, and in each virtio slot an answer that says "empty".
@ virt_new i mb ( @ v ( Vec u ) ) out ( @ ( Vec u ) ) more → Machine {
    : Machine m ( system_new mb )
    ( system_attach m ( uart_new out more ) )
    ( system_attach m ( power_new ) )
    ^ m
}

// Fill the slots nobody has taken. A driver looks into every slot the tree
// names, so an empty one has to answer: with device number 0.
@ __fill_slots Machine m → v {
    : ~ i k 0
    ~ < k VIRTIO_SLOTS {
        ? ! ( is_mapped m + VIRTIO_BASE * k VIRTIO_SIZE ) {
            ( system_attach m ( virtio_new k @ VirtioKind {
                0 0 0 ( vec_new [u] )
                \ Bus bus ( Vec i ) t i q → v {}
                \ Bus bus ( Vec i ) t → v {}
            } ) )
        } {}
        = k + k 1
    }
}

// Put a kernel in memory, ELF or a flat image, an initial file system behind
// it (`initrd`, empty for none), and the device tree at the end of memory;
// then have the hart start the kernel, in supervisor mode with the calls of
// firmware answered, or, with `bare`, in machine mode with nothing below it.
@ virt_boot Machine m ( Vec u ) kernel ( Vec u ) initrd s args b bare → !b BootErr {
    ( __fill_slots m )
    : ( Slice u ) image ( slice_from_vec [u] kernel )
    : i base . . m bus base
    : i top + base . . m bus size
    : ~ i start + base ? bare 0 KERNEL_OFFSET
    ? & >= ( vec_len [u] kernel ) 4 == ( slice_u32_le image 0 ) 1179403647 {
        ?? ( elf_load_physical . m bus image ) { T at → { = start at } F e → { ^ @ !b BootErr { F @ BootErr { BadKernel e } } } }
    } {
        ? ! ( bus_write . m bus start image 0 ( vec_len [u] kernel ) ) { ^ @ !b BootErr { F @ BootErr { NoRoom } } } {}
    }
    // from the top down: the tree, then the file system; the first word of
    // either tells whether it met the kernel
    : i n ( vec_len [u] initrd )
    : ( Vec u ) tree ( __tree m args & - - top 2097152 n -4096 n )
    : i dtb & - top ( vec_len [u] tree ) -2097152
    : i disk & - - top 2097152 n -4096
    ? | | > ( vec_len [u] tree ) 2097152 & > n 0 < disk + start KERNEL_OFFSET < dtb + base KERNEL_OFFSET { ^ @ !b BootErr { F @ BootErr { NoRoom } } } {}
    ( bus_write . m bus dtb ( slice_from_vec [u] tree ) 0 ( vec_len [u] tree ) )
    ? > n 0 { ( bus_write . m bus disk ( slice_from_vec [u] initrd ) 0 n ) } {}
    ( bus_settle m )
    ( reg_set m 10 0 )
    ( reg_set m 11 dtb )
    ( reg_pc_set m start )
    ? ! bare { ( __hand_over m ) } {}
    ^ @ !b BootErr { T T }
}

// What firmware leaves behind when it starts a kernel: supervisor mode, all
// the traps a supervisor can take delegated to it, the counters and the
// timer its own.
@ __hand_over Machine m → v {
    ( ctl_set m M_SBI 1 )
    ( hs . m hart H_PRIV PRIV_S )
    ( hs . m hart H_MEDELEG DELEG_EXC )
    ( hs . m hart H_MIDELEG DELEG_INT )
    ( hs . m hart H_MCOUNTEREN 7 )
    ( hs . m hart H_SCOUNTEREN 7 )
    ( hs . m hart H_MENVCFG | ENVCFG_STCE ENVCFG_ADUE )
}
