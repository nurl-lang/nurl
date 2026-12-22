#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""What a control group's memory limit leaves a program (AGORA-1429).

sys_mem_available is the least of MemAvailable and what every group around
the process has left. Where the groups are mounted is mountinfo's to say, not
a fixed path's: the runtime's own function, built from stdlib/runtime_core.c,
is given /proc files and a tree of groups made here.
"""

from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
CLANG = shutil.which("clang") or shutil.which("cc")
MIB = 1 << 20

MAIN = """
#include "runtime_core.c"
int main(int argc, char **argv) {
    (void)argc;
    printf("%lld\\n", nurl__cgroup_mem_left(argv[1], argv[2]));
    return 0;
}
"""


@unittest.skipUnless(sys.platform.startswith("linux") and CLANG, "Linux and a C compiler")
class CgroupMemTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory(prefix="nurl cgroup ")
        cls.dir = Path(cls.tmp.name)
        (cls.dir / "main.c").write_text(MAIN)
        cls.probe = cls.dir / "probe"
        subprocess.run([CLANG, "-O1", "-g", "-w", "-fsanitize=address,undefined", "-fno-sanitize-recover=undefined",
                        "-I", str(ROOT / "stdlib"), str(cls.dir / "main.c"), "-o", str(cls.probe), "-lm", "-lpthread", "-ldl"],
                       check=True)

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def setUp(self):
        self.case = Path(tempfile.mkdtemp(dir=self.dir))

    def group(self, where, limit, used, v2, cache=0):
        d = self.case / where
        d.mkdir(parents=True, exist_ok=True)
        names = ("memory.max", "memory.current") if v2 else ("memory.limit_in_bytes", "memory.usage_in_bytes")
        (d / names[0]).write_text(f"{limit}\n")
        (d / names[1]).write_text(f"{used}\n")
        pre = "" if v2 else "total_"
        (d / "memory.stat").write_text(f"anon 1\n{pre}inactive_file {cache}\n{pre}active_file 0\n")

    def mount(self, point, kind, opts, root="/", tags="shared:9 "):
        at = str(self.case / point).replace("\\", "\\134").replace(" ", "\\040")
        return f"37 28 0:31 {root} {at} rw,nosuid,nodev {tags}- {kind} {kind} {opts}\n"

    def left(self, cgroup, mounts, alone=True):
        # (a hierarchy the case has no mount of would be looked for in this
        # machine's usual place: an empty one stands there, last and of a
        # group nobody is under, so that any other is taken before it)
        if alone:
            mounts += self.mount("none", "cgroup", "rw,memory", root="/nobody")
            mounts += self.mount("none", "cgroup2", "rw", root="/nobody")
        (self.case / "cgroup").write_text(cgroup)
        (self.case / "mountinfo").write_text(mounts)
        r = subprocess.run([str(self.probe), str(self.case / "cgroup"), str(self.case / "mountinfo")],
                           capture_output=True, text=True)
        self.assertEqual((r.returncode, r.stderr), (0, ""))
        return int(r.stdout)

    def test_v2_the_least_of_every_level(self):
        self.group("cg", "max", 0, True)
        self.group("cg/a", 900 * MIB, 700 * MIB, True)
        self.group("cg/a/b", 500 * MIB, 100 * MIB, True)
        self.assertEqual(self.left("0::/a/b\n", self.mount("cg", "cgroup2", "rw,nsdelegate")), 200 * MIB)

    def test_v2_at_an_unusual_place_with_a_blank(self):
        self.group("odd place/cg/a", 300 * MIB, 200 * MIB, True, cache=50 * MIB)
        self.assertEqual(self.left("0::/a\n", self.mount("odd place/cg", "cgroup2", "rw", tags="")), 150 * MIB)

    def test_v1_controllers_mounted_together(self):
        self.group("cg/cpu,memory/a", 400 * MIB, 100 * MIB, False)
        mounts = self.mount("cg/pids", "cgroup", "rw,pids") + self.mount("cg/cpu,memory", "cgroup", "rw,cpu,memory")
        self.assertEqual(self.left("5:pids:/x\n4:cpu,memory:/a\n", mounts), 300 * MIB)

    def test_v1_a_controller_named_like_it_is_not_it(self):
        self.group("cg/x/a", 400 * MIB, 100 * MIB, False)
        self.assertEqual(self.left("4:memory:/a\n", self.mount("cg/x", "cgroup", "rw,memory_x,xmemory")), -1)

    def test_a_container_mounts_its_own_group(self):
        # (no group namespace: /proc/self/cgroup has the host's path, and the
        # mount shows that group as its root)
        self.group("cg", 256 * MIB, 56 * MIB, False)
        mounts = self.mount("cg", "cgroup", "rw,memory", root="/docker/0123")
        self.assertEqual(self.left("4:memory:/docker/0123\n", mounts), 200 * MIB)

    def test_the_mount_the_group_is_under(self):
        self.group("other", 10 * MIB, 0, True)
        self.group("cg/a/b", 100 * MIB, 0, True)
        mounts = self.mount("other", "cgroup2", "rw", root="/elsewhere") + self.mount("cg", "cgroup2", "rw")
        self.assertEqual(self.left("0::/a/b\n", mounts), 100 * MIB)
        # /ab is not under a mount of /a
        self.group("a", 10 * MIB, 0, True)
        self.group("cg/ab", 70 * MIB, 0, True)
        mounts = self.mount("a", "cgroup2", "rw", root="/a") + self.mount("cg", "cgroup2", "rw")
        self.assertEqual(self.left("0::/ab\n", mounts), 70 * MIB)

    def test_the_mount_that_shows_the_most_groups(self):
        # (the limit is on /a, which a mount of /a/b does not show)
        self.group("cg/a", 60 * MIB, 0, True)
        self.group("cg/a/b", 100 * MIB, 0, True)
        self.group("sub", 100 * MIB, 0, True)
        full, sub = self.mount("cg", "cgroup2", "rw"), self.mount("sub", "cgroup2", "rw", root="/a/b")
        self.assertEqual(self.left("0::/a/b\n", sub + full), 60 * MIB)
        self.assertEqual(self.left("0::/a/b\n", full + sub), 60 * MIB)
        self.assertEqual(self.left("0::/a/b\n", sub), 100 * MIB)

    def test_a_group_no_mount_has(self):
        self.group("cg", 90 * MIB, 0, True)
        self.assertEqual(self.left("0::/kube/pod\n", self.mount("cg", "cgroup2", "rw", root="/else")), 90 * MIB)

    def test_a_line_longer_than_any_buffer(self):
        self.group("cg/a", 80 * MIB, 0, True)
        long = "36 28 0:30 / /var rw - overlay overlay rw,lowerdir=" + "/l" * 9000 + "\n"
        self.assertEqual(self.left("0::/a\n", long + self.mount("cg", "cgroup2", "rw") + long), 80 * MIB)
        # … and a path that does not fit is no reason to write past one
        self.left("0::/" + "p" * 4000 + "\n", self.mount("q" * 200 + "/" + "r" * 200, "cgroup2", "rw"))

    def test_lines_cut_short(self):
        whole = self.mount("cg", "cgroup2", "rw").strip()
        for n in range(0, len(whole), 3):
            self.left("0::/a\n", whole[:n] + "\n")

    def test_no_mount_named_is_the_usual_place(self):
        # (this machine's own answer, whatever it is: the call must not fail)
        self.assertGreaterEqual(self.left("4:memory:/no/such/group\n0::/no/such/group\n", "", alone=False), -1)


if __name__ == "__main__":
    unittest.main()
