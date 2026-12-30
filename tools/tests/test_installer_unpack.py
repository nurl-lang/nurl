#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""The installer must not destroy a working install to make room for one.

`tools/get-nurl.sh` used to delete the toolchain's paths and then extract
the archive over the hole. Every failure from that point on — a truncated
archive, a full disk, a killed terminal — left a prefix with no compiler
in it, repairable only by a successful re-run. Now it unpacks into a
staging directory inside the prefix, checks the result, and only then
swaps: the destructive window is a handful of renames on one filesystem.

These controls serve a release over `file://` so the real download,
checksum and unpack path runs; nothing here reaches the network.

  python3 tools/tests/test_installer_unpack.py
"""
import concurrent.futures
import hashlib
import os
import re
import shlex
import shutil
import subprocess
import tarfile
import tempfile
import unittest
import unittest.mock
import urllib.parse

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
INSTALLER = os.path.join(ROOT, "tools", "get-nurl.sh")
VERSION = "v9.9.9"


def target_triple():
    """The same triple get-nurl.sh computes for this host."""
    machine = os.uname().machine
    cpu = {"x86_64": "x86_64", "amd64": "x86_64",
           "aarch64": "arm64", "arm64": "arm64"}.get(machine)
    system = os.uname().sysname
    if system == "Linux" and cpu:
        return "linux-%s-glibc" % cpu
    if system == "FreeBSD" and cpu == "x86_64":
        return "freebsd-x86_64"
    return None


class InstallerUnpack(unittest.TestCase):
    def setUp(self):
        self.triple = target_triple()
        if self.triple is None:
            self.skipTest("get-nurl.sh publishes no archive for this host")
        if shutil.which("curl") is None and shutil.which("wget") is None:
            self.skipTest("no curl or wget to fetch even a file:// URL")
        self.tmp = tempfile.mkdtemp(prefix="installer's unpack-")
        self.serve = os.path.join(self.tmp, "serve")
        self.prefix = os.path.join(self.tmp, "prefix")
        os.makedirs(self.serve)
        self.archive = "nurl-%s-%s.tar.gz" % (VERSION, self.triple)

    def tearDown(self):
        shutil.rmtree(self.tmp, ignore_errors=True)

    # ── fixtures ───────────────────────────────────────────────────────
    def publish(self, entries, truncate=False):
        """Write a release archive (and its checksum) into the served dir.

        `entries` maps archive-relative paths to contents; the archive's
        top-level `nurl/` directory is what --strip-components=1 removes.
        """
        staging = os.path.join(self.tmp, "stage-src", "nurl")
        shutil.rmtree(os.path.join(self.tmp, "stage-src"), ignore_errors=True)
        for rel, content in entries.items():
            path = os.path.join(staging, rel)
            os.makedirs(os.path.dirname(path), exist_ok=True)
            with open(path, "w") as fh:
                fh.write(content)
            if content.startswith("#!"):
                os.chmod(path, 0o755)
        path = os.path.join(self.serve, self.archive)
        with tarfile.open(path, "w:gz") as tar:
            tar.add(staging, arcname="nurl")
        if truncate:
            # A download that verified and then stopped part-way through
            # being unpacked: the bytes on disk are a valid prefix of a
            # gzip stream, so tar starts and then fails.
            with open(path, "rb") as fh:
                data = fh.read()
            with open(path, "wb") as fh:
                fh.write(data[: max(64, len(data) // 2)])
        with open(path, "rb") as fh:
            digest = hashlib.sha256(fh.read()).hexdigest()
        with open(path + ".sha256", "w") as fh:
            fh.write("%s  %s\n" % (digest, self.archive))

    def good_release(self):
        return {
            "bin/nurl": "#!/bin/sh\necho new-nurl\n",
            "bin/nurlc": "#!/bin/sh\necho new-nurlc\n",
            "build/nurlc": "new compiler\n",
            "stdlib/core/string.nu": "new stdlib\n",
            "nurl.sh": "new driver\n",
        }

    def prior_install(self):
        """A prefix holding a previous toolchain plus user state."""
        for rel, content in {
            "bin/nurl": "#!/bin/sh\necho old-nurl\n",
            "bin/nurlc": "#!/bin/sh\necho old-nurlc\n",
            "bin/mytool": "#!/bin/sh\necho installed-by-nurlpkg\n",
            "build/nurlc": "old compiler\n",
            "build/gone-upstream": "removed in the new release\n",
            "stdlib/core/string.nu": "old stdlib\n",
            "nurl.sh": "old driver\n",
            "credentials": "publish-token\n",
            "models/big.gguf": "tens of gigabytes, pretend\n",
        }.items():
            path = os.path.join(self.prefix, rel)
            os.makedirs(os.path.dirname(path), exist_ok=True)
            with open(path, "w") as fh:
                fh.write(content)
            if rel.startswith("bin/"):
                os.chmod(path, 0o755)

    def install(self, stop_at=None, how="kill", keeps=None, take_over=None):
        """Run the installer; with `stop_at`, end it at its Nth `mv`: killed
        (no trap runs, as when the power goes), or the rename failing; `stuck`,
        every one from there on fails, those that take the swap back too;
        `litter`, it fails and what was downloaded cannot be deleted either;
        `signal`, the terminal is closed there and at each `mv` after it;
        `half`, it copies half of a file, as between file systems, and fails
        (not one of a rename inside the staging directory: that is one step). No
        path with `keeps` in it can be deleted. `take_over`: NURL_TAKE_OVER."""
        env = dict(os.environ)
        if take_over is not None:
            env["NURL_TAKE_OVER"] = take_over
        # (What a run that was killed had downloaded goes with the test.)
        env["TMPDIR"] = os.path.join(self.tmp, "downloads")
        os.makedirs(env["TMPDIR"], exist_ok=True)
        if keeps is not None:
            shim = os.path.join(self.tmp, "keeps")
            os.makedirs(shim, exist_ok=True)
            with open(os.path.join(shim, "rm"), "w") as fh:
                fh.write("#!/bin/sh\ncase \"$*\" in *{}*) echo refused >&2; exit 1 ;; esac\n"
                         "PATH={}; exec rm \"$@\"\n".format(shlex.quote(keeps), shlex.quote(env["PATH"])))
            os.chmod(os.path.join(shim, "rm"), 0o755)
            env["PATH"] = shim + os.pathsep + env["PATH"]
        if stop_at is not None:
            shim = os.path.join(self.tmp, "shim")
            os.makedirs(shim, exist_ok=True)
            count, fired = os.path.join(shim, "count"), os.path.join(shim, "fired")
            with open(count, "w") as fh:
                fh.write("0")
            if os.path.exists(fired):
                os.remove(fired)
            with open(os.path.join(shim, "mv"), "w") as fh:
                fh.write(
                    "#!/bin/sh\nn=$(($(cat {count}) + 1)); printf %s $n > {count}\n"
                    "if [ $n {test} {at} ]; then : > {fired}; {fault}; fi\n"
                    "PATH={path}; exec mv \"$@\"\n".format(
                        count=shlex.quote(count), fired=shlex.quote(fired), path=shlex.quote(env["PATH"]),
                        test="-ge" if how in ("stuck", "signal") else "-eq", at=stop_at,
                        fault={"kill": "kill -9 $PPID; exit 1", "signal": "kill -TERM 0", "half":
                               "for a; do s=$d; d=$a; done; [ \"${s%/.part}\" != \"$s\" ] || [ ! -f \"$s\" ] || [ -d \"$d\" ] || "
                               "{ rm -f \"$d\"; head -c 5 \"$s\" > \"$d\"; }; exit 1"}.get(
                            how, "echo refused >&2; exit 1")))
            os.chmod(os.path.join(shim, "mv"), 0o755)
            rm = os.path.join(shim, "rm")
            if how == "litter":
                with open(rm, "w") as fh:
                    fh.write("#!/bin/sh\nPATH={}\nfor a; do case \"$a\" in -*) ;; {}/*) rm -rf \"$a\" ;; *) bad=1 ;; esac; done\n"
                             "[ -z \"$bad\" ]\n".format(shlex.quote(env["PATH"]), shlex.quote(self.prefix)))
                os.chmod(rm, 0o755)
            elif os.path.exists(rm):
                os.remove(rm)
            env["PATH"] = shim + os.pathsep + env["PATH"]
        env["NURL_INSTALL_BASE"] = "file://" + urllib.parse.quote(self.serve)
        env["NURL_HOME"] = self.prefix
        # No signature is published for a locally served archive; without
        # this the minisign leg fails closed, which is its own control.
        env["NURL_INSTALL_INSECURE"] = "1"
        # Run from a terminal, the installer would ask on /dev/tty whether to
        # edit the shell's startup file, and wait.
        env["NURL_NO_MODIFY_PATH"] = "1"
        r = subprocess.run(
            ["bash", INSTALLER, "--version", VERSION, "--prefix", self.prefix],
            capture_output=True, env=env, timeout=180, start_new_session=True)
        if stop_at is not None:
            # It ends badly when the fault was met, and for no other reason.
            self.assertEqual(r.returncode != 0, os.path.exists(fired),
                             r.stderr.decode("utf-8", "replace")[-2000:])
        return r

    def read(self, rel):
        with open(os.path.join(self.prefix, rel)) as fh:
            return fh.read()

    def assertNoStagingLeft(self):
        self.assertFalse(os.path.lexists(os.path.join(self.prefix, ".nurl-install")),
                         "the installer's own directory was left behind")

    # where process numbers mean what they do here, as the installer says it
    HERE = subprocess.run(["sh", "-c", """
        c() { cksum | cut -d' ' -f1; }
        id="$(cat /etc/machine-id || cat /var/lib/dbus/machine-id || sysctl -n kern.hostuuid || sysctl -n kern.uuid)"
        if [ -n "$id" ]; then here="$({ echo "$id"; uname -n; } | c)"; else here=0; fi
        here="$here.$({ cat /proc/sys/kernel/random/boot_id || sysctl -n kern.bootsessionuuid || sysctl -n kern.boot_id || echo 0; } | c)"
        echo "$here.$({ readlink /proc/self/ns/pid || echo 0; } | c)" """],
        stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, check=True).stdout.decode().strip()
    GONE = "99999999." + HERE + ".tmp."

    def owner(self, run):
        with open(os.path.join(self.prefix, ".nurl-install", "owner." + run), "w"):
            pass

    def stopped_run(self, rel, owner=GONE + "x"):
        """What a run whose process is gone has left, with the file `rel` in it."""
        path = os.path.join(self.prefix, ".nurl-install", "run." + owner, rel)
        os.makedirs(os.path.dirname(path))
        with open(path, "w") as fh:
            fh.write("the only copy\n")
        self.owner(owner)
        return os.path.relpath(path, self.prefix)

    # ── controls ───────────────────────────────────────────────────────
    def test_fresh_install(self):
        self.publish(self.good_release())
        r = self.install()
        self.assertEqual(r.returncode, 0, r.stderr.decode("utf-8", "replace")[-2000:])
        self.assertEqual(self.read("build/nurlc"), "new compiler\n")
        self.assertTrue(os.access(os.path.join(self.prefix, "bin/nurl"), os.X_OK))
        self.assertNoStagingLeft()

    def test_upgrade_replaces_toolchain_and_keeps_user_state(self):
        self.prior_install()
        self.publish(self.good_release())
        r = self.install()
        self.assertEqual(r.returncode, 0, r.stderr.decode("utf-8", "replace")[-2000:])
        self.assertEqual(self.read("build/nurlc"), "new compiler\n")
        self.assertEqual(self.read("stdlib/core/string.nu"), "new stdlib\n")
        # A file the new release dropped must not linger: build/ is
        # replaced wholesale, not merged.
        self.assertFalse(os.path.exists(os.path.join(self.prefix, "build/gone-upstream")))
        # …but user state in the same prefix survives.
        self.assertEqual(self.read("credentials"), "publish-token\n")
        self.assertEqual(self.read("models/big.gguf"), "tens of gigabytes, pretend\n")
        self.assertEqual(self.read("bin/mytool"), "#!/bin/sh\necho installed-by-nurlpkg\n")
        self.assertNoStagingLeft()

    def assertUserState(self):
        self.assertEqual(self.read("credentials"), "publish-token\n")
        self.assertEqual(self.read("models/big.gguf"), "tens of gigabytes, pretend\n")
        self.assertEqual(self.read("bin/mytool"), "#!/bin/sh\necho installed-by-nurlpkg\n")

    def test_stopped_at_any_rename_a_second_run_ends_the_job(self):
        """AGORA-1909: killed inside the swap, the prefix is ours still."""
        self.publish(self.good_release())
        stops = 0
        for k in range(1, 60):
            shutil.rmtree(self.prefix, ignore_errors=True)
            self.prior_install()
            if self.install(stop_at=k).returncode == 0:
                break
            stops += 1
            with self.subTest(killed_at=k):
                self.assertUserState()
                # (`nurl upgrade` reads the version in build/: the new one is
                # there when all the rest is.)
                if os.path.exists(os.path.join(self.prefix, "build/nurlc")) and self.read("build/nurlc") == "new compiler\n":
                    self.assertEqual(self.read("stdlib/core/string.nu"), "new stdlib\n")
                    self.assertEqual(self.read("nurl.sh"), "new driver\n")
                    self.assertEqual(self.read("bin/nurlc"), "#!/bin/sh\necho new-nurlc\n")
                r = self.install()
                self.assertEqual(r.returncode, 0, r.stderr.decode("utf-8", "replace")[-2000:])
                self.assertEqual(self.read("build/nurlc"), "new compiler\n")
                self.assertEqual(self.read("stdlib/core/string.nu"), "new stdlib\n")
                self.assertEqual(self.read("bin/nurlc"), "#!/bin/sh\necho new-nurlc\n")
                self.assertFalse(os.path.exists(os.path.join(self.prefix, "build/gone-upstream")))
                self.assertUserState()
                self.assertNoStagingLeft()
        self.assertGreaterEqual(stops, 7, "the installer was not stopped inside its swap")

    def test_a_rename_that_fails_leaves_the_prior_install_whole(self):
        self.rename_fails("fail")

    def test_half_a_copy_is_no_file_put_in_place(self):
        """Also where nothing was before: half a new command does not stay."""
        self.rename_fails("half", {"bin/nurlfmt": "#!/bin/sh\necho new-nurlfmt\n"})

    def test_bin_on_another_file_system(self):
        other = "/dev/shm"
        if not os.path.isdir(other) or os.stat(other).st_dev == os.stat(self.tmp).st_dev:
            self.skipTest("no second file system at " + other)
        elsewhere = tempfile.mkdtemp(prefix="installer's bin-", dir=other)
        self.addCleanup(shutil.rmtree, elsewhere, ignore_errors=True)
        for how in ("fail", "half"):
            self.rename_fails(how, {"bin/nurlfmt": "#!/bin/sh\necho new-nurlfmt\n"}, elsewhere)

    def rename_fails(self, how, more={}, bin_at=None):
        self.publish(dict(self.good_release(), **more))
        for k in range(1, 60):
            shutil.rmtree(self.prefix, ignore_errors=True)
            self.prior_install()
            if bin_at is not None:
                shutil.rmtree(bin_at)
                shutil.move(os.path.join(self.prefix, "bin"), bin_at)
                os.symlink(bin_at, os.path.join(self.prefix, "bin"))
            if self.install(stop_at=k, how=how).returncode == 0:
                self.assertEqual(self.read("bin/nurl"), "#!/bin/sh\necho new-nurl\n")
                break
            with self.subTest(failed_at=k, how=how):
                for rel in more:
                    self.assertFalse(os.path.exists(os.path.join(self.prefix, rel)))
                self.assertEqual(self.read("build/nurlc"), "old compiler\n")
                self.assertTrue(os.path.exists(os.path.join(self.prefix, "build/gone-upstream")))
                self.assertEqual(self.read("stdlib/core/string.nu"), "old stdlib\n")
                self.assertEqual(self.read("nurl.sh"), "old driver\n")
                self.assertEqual(self.read("bin/nurl"), "#!/bin/sh\necho old-nurl\n")
                self.assertEqual(self.read("bin/nurlc"), "#!/bin/sh\necho old-nurlc\n")
                self.assertUserState()
                self.assertNoStagingLeft()
        self.assertGreater(k, 7)

    def test_the_prefix_is_put_right_before_what_was_downloaded(self):
        self.publish(self.good_release())
        for k in range(1, 60):
            shutil.rmtree(self.prefix, ignore_errors=True)
            self.prior_install()
            if self.install(stop_at=k, how="litter").returncode == 0:
                break
            with self.subTest(failed_at=k):
                self.assertUserState()
                self.assertEqual(self.read("build/nurlc"), "old compiler\n")
                self.assertEqual(self.read("bin/nurl"), "#!/bin/sh\necho old-nurl\n")
                self.assertEqual(self.read("nurl.sh"), "old driver\n")
                self.assertNoStagingLeft()
        self.assertGreater(k, 4)

    def test_a_second_signal_does_not_break_off_the_rollback(self):
        self.publish(self.good_release())
        for k in range(1, 60):
            shutil.rmtree(self.prefix, ignore_errors=True)
            self.prior_install()
            if self.install(stop_at=k, how="signal").returncode == 0:
                break
            with self.subTest(signalled_from=k):
                self.assertEqual(self.read("build/nurlc"), "old compiler\n")
                self.assertEqual(self.read("stdlib/core/string.nu"), "old stdlib\n")
                self.assertEqual(self.read("nurl.sh"), "old driver\n")
                self.assertEqual(self.read("bin/nurl"), "#!/bin/sh\necho old-nurl\n")
                self.assertEqual(self.read("bin/nurlc"), "#!/bin/sh\necho old-nurlc\n")
                self.assertUserState()
                self.assertNoStagingLeft()
        self.assertGreater(k, 4)

    def test_a_toolchain_that_cannot_start_replaces_nothing(self):
        """…and what a run that was stopped kept is still there after it."""
        for says, status in (("error while loading shared libraries: libgone.so.5: "
                              "cannot open shared object file", 1),
                             ("Error loading shared library libgone.so.5", 127), ("no such loader", 127)):
            with self.subTest(says=says):
                shutil.rmtree(self.prefix, ignore_errors=True)
                self.prior_install()
                kept = self.stopped_run("old/docs/guide")
                release = self.good_release()
                release["build/nurlc"] = "#!/bin/sh\necho \"$0: %s\" >&2\nexit %d\n" % (says, status)
                self.publish(release)
                r = self.install()
                self.assertNotEqual(r.returncode, 0)
                self.assertIn(says.encode(), r.stdout + r.stderr)
                self.assertEqual(self.read("build/nurlc"), "old compiler\n")
                self.assertEqual(self.read("bin/nurl"), "#!/bin/sh\necho old-nurl\n")
                self.assertEqual(self.read(kept), "the only copy\n")
                self.assertUserState()
                # (…and the prefix can still be told for ours.)
                self.assertIn("owner.", " ".join(os.listdir(os.path.join(self.prefix, ".nurl-install"))))

    def test_a_directory_where_a_command_goes_is_not_deleted(self):
        self.publish(self.good_release())
        for rel in ("bin/nurlc", "nurl.sh"):
            with self.subTest(directory=rel):
                shutil.rmtree(self.prefix, ignore_errors=True)
                self.prior_install()
                os.remove(os.path.join(self.prefix, rel))
                os.makedirs(os.path.join(self.prefix, rel))
                with open(os.path.join(self.prefix, rel, "mine"), "w") as fh:
                    fh.write("mine\n")
                r = self.install()
                self.assertNotEqual(r.returncode, 0)
                self.assertIn(b"is a directory", r.stdout + r.stderr)
                self.assertEqual(self.read(rel + "/mine"), "mine\n")
                self.assertEqual(self.read("build/nurlc"), "old compiler\n")
                self.assertNoStagingLeft()

    def test_litter_that_stays_does_not_fail_the_install(self):
        self.publish(self.good_release())
        for keeps in ("run.99999999", ".nurl-install"):
            with self.subTest(keeps=keeps):
                shutil.rmtree(self.prefix, ignore_errors=True)
                self.prior_install()
                self.stopped_run("old/docs/guide")
                r = self.install(keeps=keeps)
                said = r.stdout + r.stderr
                self.assertEqual(r.returncode, 0, said.decode("utf-8", "replace")[-2000:])
                self.assertIn(b".nurl-install could not be deleted", said)
                self.assertEqual(self.read("build/nurlc"), "new compiler\n")
                self.assertUserState()

    def test_what_cannot_be_put_back_is_kept(self):
        """The rename fails, and so do those that would take the swap back:
        the old files are the only copy there is, and the next run ends it."""
        self.publish(self.good_release())
        kept = 0
        for k in range(1, 60):
            shutil.rmtree(self.prefix, ignore_errors=True)
            self.prior_install()
            r = self.install(stop_at=k, how="stuck")
            if r.returncode == 0:
                break
            with self.subTest(stuck_from=k):
                held = {}
                for top, _, names in os.walk(self.prefix):
                    for name in names:
                        if name.startswith("owner."):
                            continue
                        with open(os.path.join(top, name)) as fh:
                            held[fh.read()] = os.path.join(top, name)
                for old in ("old compiler\n", "old stdlib\n", "old driver\n",
                            "#!/bin/sh\necho old-nurl\n", "#!/bin/sh\necho old-nurlc\n"):
                    self.assertIn(old, held)
                if any("/.nurl-install/" in path for path in held.values()):
                    kept += 1
                    self.assertIn(b"are kept in", r.stdout + r.stderr)
                self.assertUserState()
                r = self.install()
                self.assertEqual(r.returncode, 0, r.stderr.decode("utf-8", "replace")[-2000:])
                self.assertEqual(self.read("build/nurlc"), "new compiler\n")
                self.assertUserState()
                self.assertNoStagingLeft()
        self.assertGreater(kept, 4)

    def test_a_first_install_that_fails_leaves_nothing(self):
        self.publish(self.good_release())
        for k in range(1, 60):
            shutil.rmtree(self.prefix, ignore_errors=True)
            if self.install(stop_at=k, how="fail").returncode == 0:
                break
            with self.subTest(failed_at=k):
                self.assertEqual(os.listdir(self.prefix), [])
        self.assertGreater(k, 4)

    def test_a_link_is_put_back_as_the_link_it_was(self):
        self.publish(self.good_release())
        for k in range(1, 60):
            shutil.rmtree(self.prefix, ignore_errors=True)
            self.prior_install()
            link = os.path.join(self.prefix, "bin/nurl")
            os.rename(link, link + "-real")
            os.symlink("nurl-real", link)
            if self.install(stop_at=k, how="fail").returncode == 0:
                break
            with self.subTest(failed_at=k):
                self.assertEqual(os.readlink(link), "nurl-real")
                self.assertEqual(self.read("bin/nurl"), "#!/bin/sh\necho old-nurl\n")
        self.assertGreater(k, 7)

    def test_a_directory_named_as_the_installers_is_no_proof(self):
        """Somebody's own directory, whatever a name in it looks like."""
        self.publish(self.good_release())
        for rel in (".nurl-install/photo", ".nurl-install/run.1.tmp.x/old/photo", ".nurl-install",
                    ".nurl-install/owner.1", ".stage.2024/nurl/photo"):
            with self.subTest(theirs=rel):
                shutil.rmtree(self.prefix, ignore_errors=True)
                for name in (rel, "docs/thesis"):
                    path = os.path.join(self.prefix, name)
                    os.makedirs(os.path.dirname(path), exist_ok=True)
                    with open(path, "w") as fh:
                        fh.write("mine\n")
                r = self.install()
                self.assertNotEqual(r.returncode, 0)
                self.assertIn(b"refusing to overwrite", r.stderr)
                self.assertEqual(self.read(rel), "mine\n")
                self.assertEqual(self.read("docs/thesis"), "mine\n")

    def test_an_empty_directory_of_that_name_is_no_proof(self):
        self.publish(self.good_release())
        os.makedirs(os.path.join(self.prefix, "docs"))
        os.makedirs(os.path.join(self.prefix, ".nurl-install"))
        r = self.install()
        self.assertNotEqual(r.returncode, 0)
        self.assertIn(b"refusing to overwrite", r.stderr)
        # (…but beside nothing else, a run was stopped in its first step.)
        os.rmdir(os.path.join(self.prefix, "docs"))
        self.assertEqual(self.install().returncode, 0)
        self.assertNoStagingLeft()

    def test_a_file_in_the_place_of_the_installers_directory(self):
        self.publish(self.good_release())
        self.prior_install()
        with open(os.path.join(self.prefix, ".nurl-install"), "w") as fh:
            fh.write("mine\n")
        r = self.install()
        self.assertNotEqual(r.returncode, 0)
        self.assertIn(b"move it away", r.stderr)
        self.assertEqual(self.read(".nurl-install"), "mine\n")
        self.assertEqual(self.read("build/nurlc"), "old compiler\n")

    def test_the_sweep_takes_what_a_stopped_run_left_and_nothing_else(self):
        """In a prefix whose name has a line break: a path is one path."""
        beside = self.prefix
        self.prefix += "\nand more"
        self.publish(self.good_release())
        self.prior_install()
        os.makedirs(beside)
        with open(os.path.join(beside, "mine"), "w") as fh:
            fh.write("mine\n")
        self.stopped_run("old/build/nurlc")
        for theirs in (".nurl-install/photos", ".stage.2024/nurl"):
            os.makedirs(os.path.join(self.prefix, theirs))
        r = self.install()
        self.assertEqual(r.returncode, 0, r.stderr.decode("utf-8", "replace")[-2000:])
        # (with what says that the directory is the installers', so that the
        # next one goes in too)
        for _ in range(2):
            inside = sorted(os.listdir(os.path.join(self.prefix, ".nurl-install")))
            self.assertEqual([n.split(".")[0] for n in inside], ["owner", "photos"])
            self.assertEqual(self.install().returncode, 0)
        self.assertTrue(os.path.isdir(os.path.join(self.prefix, ".stage.2024/nurl")))
        with open(os.path.join(beside, "mine")) as fh:
            self.assertEqual(fh.read(), "mine\n")

    def test_one_run_at_a_time(self):
        """A second one replaces nothing while the first is in its swap."""
        self.publish(self.good_release())
        self.prior_install()
        kept = self.stopped_run("old/build/nurlc", "%d.%s.tmp.x" % (os.getpid(), self.HERE))
        r = self.install()
        self.assertNotEqual(r.returncode, 0)
        self.assertIn(b"another installer", r.stderr)
        self.assertEqual(self.read(kept), "the only copy\n")
        self.assertEqual(self.read("build/nurlc"), "old compiler\n")
        self.assertEqual(sorted(os.listdir(os.path.join(self.prefix, ".nurl-install"))),
                         [n + ".%d.%s.tmp.x" % (os.getpid(), self.HERE) for n in ("owner", "run")])

    def test_a_run_stopped_as_it_took_over_is_taken_over(self):
        self.publish(self.good_release())
        self.prior_install()
        self.stopped_run("old/build/nurlc")
        for n in (2, 3):
            self.owner(self.GONE + str(n))
        r = self.install()
        self.assertEqual(r.returncode, 0, r.stderr.decode("utf-8", "replace")[-2000:])
        self.assertNoStagingLeft()

    def test_one_stopped_as_it_asked_does_not_hide_one_at_work(self):
        self.publish(self.good_release())
        live = subprocess.Popen(["sleep", "60"])
        self.addCleanup(live.wait)
        self.addCleanup(live.kill)
        for gone in (self.GONE + "z", self.GONE + "0", None):
            for run in (True, False):
                shutil.rmtree(self.prefix, ignore_errors=True)
                self.prior_install()
                os.makedirs(os.path.join(self.prefix, ".nurl-install"))
                self.owner("%d.%s.tmp.a" % (live.pid, self.HERE))
                if run:
                    os.makedirs(os.path.join(self.prefix, ".nurl-install", "run.%d.%s.tmp.a" % (live.pid, self.HERE), "old"))
                if gone:
                    self.owner(gone)
                before = sorted(os.listdir(os.path.join(self.prefix, ".nurl-install")))
                r = self.install()
                self.assertNotEqual(r.returncode, 0)
                self.assertIn(b"another installer (process %d)" % live.pid, r.stderr)
                self.assertEqual(sorted(os.listdir(os.path.join(self.prefix, ".nurl-install"))), before)
                self.assertEqual(self.read("build/nurlc"), "old compiler\n")

    def test_a_process_number_of_elsewhere_or_before(self):
        """Of another machine or container it says nothing; before a restart, gone."""
        self.publish(self.good_release())
        machine, boot, container = self.HERE.split(".")
        for where, gone in (((machine, boot, "1"), False), (("1", boot, container), False), (("1", "1", "1"), False),
                            ((machine, "1", container), machine != "0"), ((machine, "1", "1"), machine != "0")):
            for pid in ("99999999", "1"):
                with self.subTest(where=where, pid=pid):
                    shutil.rmtree(self.prefix, ignore_errors=True)
                    self.prior_install()
                    kept = self.stopped_run("old/build/nurlc", ".".join((pid,) + where) + ".tmp.x")
                    r = self.install()
                    if gone:
                        self.assertEqual(r.returncode, 0, r.stderr.decode("utf-8", "replace")[-2000:])
                        self.assertNoStagingLeft()
                        continue
                    self.assertNotEqual(r.returncode, 0)
                    self.assertIn(b"another machine or container", r.stderr)
                    self.assertEqual(self.read(kept), "the only copy\n")
                    self.assertEqual(self.read("build/nurlc"), "old compiler\n")
                    # (The way in is the one it says, and only for that run.)
                    run = re.search(rb"NURL_TAKE_OVER='(\S+)'", r.stderr).group(1).decode()
                    self.assertNotEqual(self.install(take_over=run + "x").returncode, 0)
                    # (…and for two, where the one that took over was stopped too)
                    self.owner(".".join(("99999998",) + where) + ".tmp.y")
                    r = self.install(take_over=run)
                    self.assertNotEqual(r.returncode, 0)
                    both = re.search(rb"NURL_TAKE_OVER='([^']+)'", r.stderr).group(1).decode()
                    self.assertEqual(both.split()[0], run)
                    self.assertEqual(self.install(take_over=both).returncode, 0)
                    self.assertNoStagingLeft()

    def test_two_containers_with_one_prefix(self):
        """One at work, in a process namespace of its own, where its number is another."""
        apart = ["unshare", "--user", "--map-root-user", "--pid", "--fork", "--mount-proc"]
        if shutil.which("unshare") is None or subprocess.run(apart + ["true"], stderr=subprocess.DEVNULL).returncode:
            self.skipTest("no process namespaces here")
        self.publish(self.good_release())
        self.prior_install()
        work = os.path.join(self.prefix, ".nurl-install")
        os.makedirs(work)
        live = subprocess.Popen(apart + ["sh", "-c", """
            c() { cksum | cut -d' ' -f1; }
            : > "$1/owner.$$.1.$(cat /proc/sys/kernel/random/boot_id | c).$(readlink /proc/self/ns/pid | c).tmp.x"
            echo ready; exec sleep 60""", "sh", work], stdout=subprocess.PIPE)
        self.addCleanup(live.stdout.close)
        self.addCleanup(live.wait)
        self.addCleanup(live.kill)
        self.assertEqual(live.stdout.readline(), b"ready\n")
        r = self.install()
        self.assertNotEqual(r.returncode, 0)
        self.assertIn(b"another machine or container", r.stderr)
        self.assertEqual(self.read("build/nurlc"), "old compiler\n")

    def test_a_directory_of_that_name_with_somebodys_files(self):
        """Beside a toolchain and beside nothing: neither says whose they are."""
        self.publish(self.good_release())
        for prior in (True, False):
            for rel in ("run.1.tmp.x/old/photo", "photo", "owner.txt", "owner.1.tmp.x"):
                with self.subTest(prior=prior, rel=rel):
                    shutil.rmtree(self.prefix, ignore_errors=True)
                    if prior:
                        self.prior_install()
                    path = os.path.join(self.prefix, ".nurl-install", rel)
                    os.makedirs(os.path.dirname(path))
                    with open(path, "w") as fh:
                        fh.write("mine\n")
                    r = self.install()
                    self.assertNotEqual(r.returncode, 0)
                    self.assertIn(b"move it away", r.stderr)
                    self.assertEqual(self.read(".nurl-install/" + rel), "mine\n")
                    if prior:
                        self.assertEqual(self.read("build/nurlc"), "old compiler\n")

    def test_a_first_install_that_fails_again_can_be_run_again(self):
        """An empty bin/ from before, and nothing else that says whose it is."""
        self.publish(self.good_release())
        self.stopped_run("old/x")
        os.makedirs(os.path.join(self.prefix, "bin"))
        shutil.rmtree(os.path.join(self.prefix, ".nurl-install", "run." + self.GONE + "x"))
        self.assertNotEqual(self.install(stop_at=2, how="fail").returncode, 0)
        self.assertEqual(os.listdir(os.path.join(self.prefix, "bin")), [])
        self.assertEqual(self.install().returncode, 0)
        self.assertNoStagingLeft()

    def test_of_many_that_find_a_stopped_run_one_takes_over(self):
        self.publish(self.good_release())
        for _ in range(5):
            shutil.rmtree(self.prefix, ignore_errors=True)
            self.prior_install()
            self.stopped_run("old/build/nurlc")
            with concurrent.futures.ThreadPoolExecutor(6) as pool:
                runs = list(pool.map(lambda _: self.install(), range(6)))
            self.assertIn(0, [r.returncode for r in runs])
            for r in runs:
                if r.returncode != 0:
                    self.assertIn(b"another installer", r.stderr)
            self.assertEqual(self.read("build/nurlc"), "new compiler\n")
            self.assertEqual(self.read("stdlib/core/string.nu"), "new stdlib\n")
            self.assertEqual(self.read("bin/nurlc"), "#!/bin/sh\necho new-nurlc\n")
            self.assertUserState()
            self.assertNoStagingLeft()

    def test_a_run_that_ends_while_another_looks_is_no_stranger(self):
        """Another run's directory is listed, and gone before its owner is read."""
        self.publish(self.good_release())
        self.prior_install()
        work = os.path.join(self.prefix, ".nurl-install")
        self.stopped_run("old/build/nurlc")
        shim, done = os.path.join(self.tmp, "ls-shim"), os.path.join(self.tmp, "listed")
        os.makedirs(shim)
        with open(os.path.join(shim, "ls"), "w") as fh:
            fh.write("#!/bin/sh\nPATH={path}\nls \"$@\"; r=$?\n"
                     "if [ \"$2\" = {work} ] && [ ! -e {done} ]; then : > {done}; rm -rf {work}; fi\nexit $r\n".format(
                         path=shlex.quote(os.environ["PATH"]), work=shlex.quote(work), done=shlex.quote(done)))
        os.chmod(os.path.join(shim, "ls"), 0o755)
        with unittest.mock.patch.dict(os.environ, {"PATH": shim + os.pathsep + os.environ["PATH"]}):
            r = self.install()
        self.assertTrue(os.path.exists(done))
        self.assertEqual(r.returncode, 0, r.stderr.decode("utf-8", "replace")[-2000:])
        self.assertEqual(self.read("build/nurlc"), "new compiler\n")
        self.assertNoStagingLeft()

    def test_a_first_install_stuck_on_the_way_can_be_run_again(self):
        self.publish(self.good_release())
        for k in range(1, 60):
            shutil.rmtree(self.prefix, ignore_errors=True)
            if self.install(stop_at=k, how="stuck").returncode == 0:
                break
            with self.subTest(stuck_from=k):
                r = self.install()
                self.assertEqual(r.returncode, 0, r.stderr.decode("utf-8", "replace")[-2000:])
                self.assertNoStagingLeft()
        self.assertGreater(k, 4)

    def test_a_first_install_stopped_while_unpacking_is_no_obstacle(self):
        self.stopped_run("nurl/zig/half.zig")
        self.publish(self.good_release())
        r = self.install()
        self.assertEqual(r.returncode, 0, r.stderr.decode("utf-8", "replace")[-2000:])
        self.assertNoStagingLeft()

    def test_failed_unpack_leaves_prior_install_intact(self):
        """The case the staging directory exists for."""
        self.prior_install()
        self.publish(self.good_release(), truncate=True)
        r = self.install()
        self.assertNotEqual(r.returncode, 0, "a truncated archive must not install")
        self.assertEqual(self.read("build/nurlc"), "old compiler\n")
        self.assertEqual(self.read("stdlib/core/string.nu"), "old stdlib\n")
        self.assertEqual(self.read("nurl.sh"), "old driver\n")
        self.assertTrue(os.access(os.path.join(self.prefix, "bin/nurlc"), os.X_OK))
        self.assertEqual(self.read("credentials"), "publish-token\n")
        self.assertNoStagingLeft()

    def test_incomplete_archive_leaves_prior_install_intact(self):
        """An archive that unpacks but ships no `bin/nurl`."""
        self.prior_install()
        release = self.good_release()
        del release["bin/nurl"]
        self.publish(release)
        r = self.install()
        self.assertNotEqual(r.returncode, 0, "an archive with no bin/nurl must not install")
        self.assertEqual(self.read("build/nurlc"), "old compiler\n")
        self.assertEqual(self.read("bin/nurl"), "#!/bin/sh\necho old-nurl\n")
        self.assertNoStagingLeft()

    def test_checksum_mismatch_never_reaches_the_prefix(self):
        """Fail-closed before unpacking — the existing check, pinned here
        against the staged path so a future edit cannot reorder them."""
        self.prior_install()
        self.publish(self.good_release())
        with open(os.path.join(self.serve, self.archive + ".sha256"), "w") as fh:
            fh.write("%s  %s\n" % ("0" * 64, self.archive))
        r = self.install()
        self.assertNotEqual(r.returncode, 0)
        self.assertIn(b"checksum mismatch", r.stderr)
        self.assertEqual(self.read("build/nurlc"), "old compiler\n")
        self.assertNoStagingLeft()

    def test_refuses_a_prefix_that_is_not_an_install(self):
        """The pre-existing guard: a non-empty directory that is not ours."""
        os.makedirs(os.path.join(self.prefix, "someone-elses"))
        with open(os.path.join(self.prefix, "someone-elses", "data"), "w") as fh:
            fh.write("not a NURL install\n")
        self.publish(self.good_release())
        r = self.install()
        self.assertNotEqual(r.returncode, 0)
        self.assertIn(b"refusing to overwrite", r.stderr)
        self.assertEqual(self.read("someone-elses/data"), "not a NURL install\n")
        self.assertNoStagingLeft()


if __name__ == "__main__":
    unittest.main(verbosity=2)
