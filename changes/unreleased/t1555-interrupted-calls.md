### Fixed

- **A signal the program handles changes nothing of what it reads and writes** (AGORA-1555). Any call that slept when the signal came failed: `read_line` reported the end of the input, or gave a line typed in two parts as two lines; `nurl_read_int` stopped in the middle of a number; what stdout was writing to a full pipe was lost (12 of 280 KB in the test); `read_file` of a FIFO failed; `process_run_inherit` gave -1 for a child that ended well. The handlers are installed with `SA_RESTART` now, which covers every C library in the process, and the calls on files, pipes and children are made again.
- **An interrupted or partial read or write of a file is no error** (AGORA-1555), as NFS and FUSE answer now and then: `pfile_open`, `file_sync`, `dir_sync`, `file_map`, `fd_write_all`, the Unix sockets of `std/unixsock.nu`, and the file-backed block device, which took a short read for a broken disk.
- **`proc_read_line`'s timeout is for the whole line, and it is kept** (AGORA-1555), on Windows too. Each part of a line, and each signal, started it over, so a child that wrote a byte now and then held the caller; and while a child wrote without a pause (`yes`) the call looked neither at the clock nor for the line it had, and went on filling memory. A long line is read in linear time.
- **nurlc no longer ends with 0 when half its module is written** (AGORA-1567). On a disk that filled up it noticed only a failure of the very last flush.
- **`csv_table_write` answers F when the disk is full** (AGORA-1567); it looked at the open alone.

### Changed

- **A signal no longer ends a read that waits** (AGORA-1555). A program with a handler for SIGINT that sat in `nurl_read_line` came back at Ctrl-C and could dispatch the signal; it waits on now until input comes. Migration: poll `signal_pipe_fd` beside standard input, or watch `signal_pending` from another thread (`stdlib/std/signal.nu`).
- **A program whose output did not all reach standard output says so and ends with 1** (AGORA-1567), as Python, the shell and coreutils do; it ended with 0. A closed standard output, or a pipe whose reader has left (`prog | head`), is no error.
- **Breaking: `file_close` returns `!v IoErr`** (AGORA-1567): F when not all that was written reached the file. What `file_write_chunk` had left in the buffer was lost without a word on a full disk. A call that ignores the answer compiles as before; `^ ( file_close f )` in a function that returns nothing does not. Migration: `( file_close f )  ^`.
- **Breaking, as `file_close`: `csv_writer_close` and `csv_dict_writer_close` return `b`**, T when every row reached the file, and `csv_writer_ok` says it at any time (AGORA-1567). A path that could not be opened was silent.

### Added

- **`tools/fuzz/faults.sh`** runs the tests that use files, pipes and processes while the kernel gives its rare answers: a part of a read, a call a signal interrupted (AGORA-1555). CI runs it, the weekly run with every network test too. `tools/tests/test_signals_io.py` sends real signals, and `tools/check_restarted_calls.sh` keeps raw calls out of the library.
