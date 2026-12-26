### Fixed

- **An upgrade stopped on the way left no toolchain, and the installer would not repair it** (AGORA-1909): it deleted the old directories before the new ones were in place, seconds for the bundled zig's 20 000 files on Windows, and the next run called the prefix "not a NURL install". Both installers now rename the old files aside, rename the new ones in, and delete the old last. Stopped at any point, running the installer again ends the job. A rename that fails (a file another program holds open) puts the old toolchain back, and what will not go back is kept, with a word on where.
- **The Windows installer deleted any file in the prefix named `<name>.old-<something>`**: now only backups of the toolchain's own paths (`zig.old-<id>`, `bin\nurl.exe.old-<id>`) go.
