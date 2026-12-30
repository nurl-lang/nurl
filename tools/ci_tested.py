#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""Has the pull request's own run already tested what this queue group is?

    tools/ci_tested.py marker KIND            the name of this commit's marker
    tools/ci_tested.py ask KIND WORKFLOW      true or false

A pull request's run tests its merge with main. When main has not moved since,
the queue's group for it is the same files on the same base, and the jobs both
runs have would answer the same again. The run of a pull request leaves an
artifact named after the two trees (HEAD's and its first parent's); `ask`, in
the queue, is `true` only when

  - the group is one pull request's (the branch the queue made names it),
  - an artifact of that name is there, not expired,
  - it was left by a run of WORKFLOW for that pull request's present head,
  - and that run as a whole passed.

Everything else is `false`, an answer that cannot be read included: the jobs
then run. HEAD's first parent must be in the checkout (`fetch-depth: 2`).
"""
import json
import os
import re
import subprocess
import sys

QUEUE = re.compile(r"^refs/heads/gh-readonly-queue/main/pr-(\d+)-[0-9a-f]{40}$")


def tree(rev):
    return subprocess.run(["git", "-c", "safe.directory=*", "rev-parse", "--verify", rev + "^{tree}"],
                          check=True, capture_output=True, text=True).stdout.strip()


def marker(kind, tree_of=tree):
    return f"tested-{kind}-{tree_of('HEAD')}-{tree_of('HEAD^1')}"


def gh(path):
    return json.loads(subprocess.run(["gh", "api", path], check=True, capture_output=True, text=True).stdout)


def tested(name, workflow, repo, ref, api=gh):
    m = QUEUE.match(ref or "")
    if not m:
        return False
    head = api(f"repos/{repo}/pulls/{m[1]}")["head"]["sha"]
    for a in api(f"repos/{repo}/actions/artifacts?name={name}&per_page=100")["artifacts"]:
        if a["name"] != name or a["expired"] or a["workflow_run"]["head_sha"] != head:
            continue
        run = api(f"repos/{repo}/actions/runs/{a['workflow_run']['id']}")
        if (run["event"] == "pull_request" and run["head_sha"] == head and run["conclusion"] == "success"
                and run["path"].split("@")[0] == f".github/workflows/{workflow}"):
            print(f"ci_tested: {run['html_url']} tested these files on this base", file=sys.stderr)
            return True
    return False


def main(argv):
    if len(argv) == 2 and argv[0] == "marker":
        print(marker(argv[1]))
    elif len(argv) == 3 and argv[0] == "ask":
        try:
            yes = tested(marker(argv[1]), argv[2], os.environ["GITHUB_REPOSITORY"], os.environ.get("GITHUB_REF"))
        except (subprocess.CalledProcessError, OSError, ValueError, KeyError, TypeError) as e:
            print(f"ci_tested: no answer ({e!r}); the jobs run", file=sys.stderr)
            yes = False
        print("true" if yes else "false")
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main(sys.argv[1:])
