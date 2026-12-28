/* Copyright (c) 2026 The NURL Project Developers
 * SPDX-License-Identifier: MIT OR Apache-2.0
 *
 * What the runtime a release ships asks of glibc that a glibc from 2.28 to
 * 2.31 does not have. nurl.sh links this object there, and only there: a
 * newer glibc has the variable, and the runtime reads glibc's own.
 *
 * 0 is "there may be other threads", which is always a safe answer: every
 * lock is taken. That glibc cannot say when a process has one thread. */
const char __libc_single_threaded = 0;
