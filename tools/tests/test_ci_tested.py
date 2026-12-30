#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""Controls for tools/ci_tested.py (AGORA-2063).

A wrong `true` lands a commit whose jobs never ran, so each condition is
taken away in turn and the answer must turn to `false`.
"""
import copy
import os
import subprocess
import sys
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
TOOL = os.path.join(ROOT, "tools", "ci_tested.py")
sys.path.insert(0, os.path.join(ROOT, "tools"))
import ci_tested  # noqa: E402

REF = "refs/heads/gh-readonly-queue/main/pr-7-" + "a" * 40
NAME = "tested-ci-t-b"
WORLD = {
    "repos/o/r/pulls/7": {"head": {"sha": "h"}},
    f"repos/o/r/actions/artifacts?name={NAME}&per_page=100": {"artifacts": [
        {"name": NAME, "expired": False, "workflow_run": {"id": 1, "head_sha": "h"}}]},
    "repos/o/r/actions/runs/1": {"event": "pull_request", "head_sha": "h", "conclusion": "success",
                                 "path": ".github/workflows/ci.yml", "html_url": "u"},
}
ART = f"repos/o/r/actions/artifacts?name={NAME}&per_page=100"
RUN = "repos/o/r/actions/runs/1"


def ask(world=WORLD, ref=REF, workflow="ci.yml", name=NAME):
    return ci_tested.tested(name, workflow, "o/r", ref, world.__getitem__)


class Answer(unittest.TestCase):
    def without(self, edit):
        w = copy.deepcopy(WORLD)
        edit(w)
        return ask(w)

    def test_all_of_it_holds(self):
        self.assertTrue(ask())

    def test_not_a_queue_group(self):
        for ref in (None, "", "refs/heads/main", "refs/pull/7/merge", "refs/heads/x/gh-readonly-queue/main/pr-7-" + "a" * 40):
            self.assertFalse(ask(ref=ref))

    def test_another_workflow(self):
        self.assertFalse(ask(workflow="certify.yml"))

    def test_no_artifact(self):
        self.assertFalse(self.without(lambda w: w[ART].update(artifacts=[])))

    def test_expired(self):
        self.assertFalse(self.without(lambda w: w[ART]["artifacts"][0].update(expired=True)))

    def test_the_pull_request_was_pushed_since(self):
        self.assertFalse(self.without(lambda w: w["repos/o/r/pulls/7"]["head"].update(sha="h2")))

    def test_the_artifact_is_another_heads(self):
        self.assertFalse(self.without(lambda w: w[ART]["artifacts"][0]["workflow_run"].update(head_sha="x")))

    def test_the_run_did_not_pass(self):
        for c in ("failure", "cancelled", None):
            self.assertFalse(self.without(lambda w: w[RUN].update(conclusion=c)))

    def test_the_run_was_not_a_pull_requests(self):
        self.assertFalse(self.without(lambda w: w[RUN].update(event="workflow_dispatch")))


class Command(unittest.TestCase):
    ENV = dict(os.environ, GIT_AUTHOR_NAME="t", GIT_AUTHOR_EMAIL="t@example.invalid", GIT_COMMITTER_NAME="t",
               GIT_COMMITTER_EMAIL="t@example.invalid", GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_SYSTEM=os.devnull,
               GITHUB_REPOSITORY="o/r", GITHUB_REF=REF)

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.git("init", "-q")

    def git(self, *a):
        return subprocess.run(["git", *a], cwd=self.tmp.name, env=self.ENV, check=True, capture_output=True, text=True).stdout.strip()

    def commit(self, text):
        with open(os.path.join(self.tmp.name, "f"), "w") as f:
            f.write(text)
        self.git("add", "f")
        self.git("commit", "-q", "-m", text)

    def tool(self, *a, **env):
        return subprocess.run([sys.executable, TOOL, *a], cwd=self.tmp.name, env=dict(self.ENV, **env), capture_output=True, text=True)

    def test_the_marker_names_both_trees(self):
        self.commit("1")
        self.commit("2")
        self.assertEqual(self.tool("marker", "ci").stdout.strip(),
                         f"tested-ci-{self.git('rev-parse', 'HEAD^{tree}')}-{self.git('rev-parse', 'HEAD^1^{tree}')}")

    def test_no_marker_without_the_base(self):
        self.commit("1")
        self.assertNotEqual(self.tool("marker", "ci").returncode, 0)

    def test_no_answer_is_false(self):
        self.commit("1")
        self.assertEqual(self.tool("ask", "ci", "ci.yml").stdout, "false\n")
        self.commit("2")
        # (a `gh` that fails)
        with open(os.path.join(self.tmp.name, "gh"), "w") as f:
            f.write("#!/bin/sh\nexit 1\n")
        os.chmod(os.path.join(self.tmp.name, "gh"), 0o755)
        r = self.tool("ask", "ci", "ci.yml", PATH=self.tmp.name + os.pathsep + os.environ["PATH"])
        self.assertEqual((r.returncode, r.stdout), (0, "false\n"))


if __name__ == "__main__":
    unittest.main()
