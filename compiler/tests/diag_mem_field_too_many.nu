// diag_mem_field_too_many.nu — a record kept by columns has up to 55 fields.
$ `stdlib/std/soa.nu`

: Wide { i f0 i f1 i f2 i f3 i f4 i f5 i f6 i f7 i f8 i f9 i f10 i f11 i f12 i f13 i f14 i f15 i f16 i f17 i f18 i f19 i f20 i f21 i f22 i f23 i f24 i f25 i f26 i f27 i f28 i f29 i f30 i f31 i f32 i f33 i f34 i f35 i f36 i f37 i f38 i f39 i f40 i f41 i f42 i f43 i f44 i f45 i f46 i f47 i f48 i f49 i f50 i f51 i f52 i f53 i f54 i f55 }

@ main → i { ^ ( soa_len [Wide] ( soa_new [Wide] ) ) }
