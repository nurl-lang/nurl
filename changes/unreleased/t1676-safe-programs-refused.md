### Fixed

- **`nurl-cert` accepts safe programs it refused** (AGORA-1676, AGORA-1669, AGORA-1656): a number stored into a struct's field while a view of another field is held, a `Vec` written through a `slice_window`, the text of a local handed back (`^ ( string_data x )`), and a closure that changes what it captured through a function (`box_set`, or one of your own).
