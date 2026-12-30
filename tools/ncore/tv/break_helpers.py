#!/usr/bin/env python3
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""Break each helper that nurlc writes and see that `nurl-cert tv` does not validate it.

    break_helpers.py <module.ll> <module.core> [--each N]

A helper is known to its callers by its name (`__nurl_cloneif_T`, `__cenv_clone.F` …), so its
body has to be the one that name stands for (AGORA-2107). Of each family up to N (3) helpers of
the module are edited, one edit at a time: the last store gone, the last call gone or made
twice, the parameter handed back for the result; of an environment's copies, one capture's copy
gone; of an
enum's, a variant or a payload mistaken for another; and of a slice's, an element passed over or shared. The helper as it is must be `validated`, and none of its edits.

NURL_CERT: the nurl-cert to ask (default: nurl-cert). Exit status 1 when one edit is validated,
or no helper of a family named with --need is there to break.
"""
import argparse
import collections
import os
import re
import subprocess
import sys
import tempfile

# What the edits must not get past. Not here: the hooks of the cycle collector and of the thread
# check (`__cenv_trace`, `__cenv_sendck` …), which release nothing, and `__nurl_zero_if.N`, whose
# body is asked for at each call.
FAMILY = re.compile(
    r"(__nurl_cloneifkr?|__nurl_cloneif|__nurl_cloneslot|__nurl_cloneptr|__nurl_clone|__dropifv?|__jdrop"
    r"|__cenv_(?:clone|oclone|adopt|drop|odrop))(?=[_.])"
    r"|(__nurl_(?:clear_if|ret_own|ret_owned_ask|ret_owned_pub|hown_pub|hown_fwd|rawstr_release"
    r"|rawstr_handback|argxfer|argxfen|view_take|taken_check))$")


def edits(name, body):
    lines = body.split("\n")
    last = {}
    for i, l in enumerate(lines):
        if l.startswith("  store "):
            last["store"] = i
        # (a registration's end does nothing the second time)
        if re.match(r"  (tail |musttail )?call void ", l) and "@nurl_journal_" not in l:
            last["call"] = i
    if "store" in last:
        yield "the last store gone", lines[:last["store"]] + lines[last["store"] + 1:]
    if "call" in last:
        yield "the last call gone", lines[:last["call"]] + lines[last["call"] + 1:]
        if "musttail" not in lines[last["call"]]:
            yield "the last call twice", lines[:last["call"] + 1] + lines[last["call"]:]
    par = re.search(r"(%\w+)\)[^)]*\{$", lines[0])
    if par and any(re.match(r"  ret .* %\w+$", l) for l in lines):
        out = [re.sub(r"^(  ret .* )%\w+$", lambda m: m.group(1) + par.group(1), l) for l in lines]
        # (only where the parameter is of the result's type: a value handed back)
        ret = re.match(r"define (?:linkonce_odr )?(.*) @", lines[0]).group(1)
        if out != lines and ("%s %s)" % (ret, par.group(1))) in lines[0]:
            yield "its parameter handed back", out
    # An enum's copy, or its payload's (AGORA-2051).
    for i, l in enumerate(lines):
        m = re.match(r"(  %c\d+ = icmp eq i64 %t, )(\d+)$", l)
        if m:
            yield "variant %s asked for as another" % m.group(2), (
                lines[:i] + [m.group(1) + str(int(m.group(2)) + 70)] + lines[i + 1:])
        m = re.match(r"(  (%\w+) = call i64 @__nurl_cloneslot_)([\w.$]+)\(i64 (%\w+)\)$", l)
        if m:
            yield "payload copy %s handed back as it was" % m.group(2), [
                x if j <= i else re.sub(re.escape(m.group(2)) + r"\b", m.group(4), x) for j, x in enumerate(lines)]
            yield "payload copy %s made as another type's" % m.group(2), lines[:i] + [
                "%s%s(i64 %s)" % (m.group(1), "Vec__u8" if m.group(3) != "Vec__u8" else "String", m.group(4))] + lines[i + 1:]
        m = re.match(r"(  %\w+ = insertvalue .*, i64 %\w+, )(\d+)$", l)
        if m:
            yield "payload copy put in another place", lines[:i] + [m.group(1) + str(int(m.group(2)) + 1)] + lines[i + 1:]
    if name.startswith("__nurl_cloneslot_"):
        for i, l in enumerate(lines):
            if l == "  ret i64 %r":
                yield "the slot handed back for its copy", lines[:i] + ["  ret i64 %s"] + lines[i + 1:]
            if l == "  ret i64 0":
                yield "a slot of nothing copied to something", lines[:i] + ["  ret i64 8"] + lines[i + 1:]
    # A closure's copy: of its environment, not of its code.
    if name.startswith("__nurl_clone_fn"):
        for i, l in enumerate(lines):
            if re.match(r"  %e = extractvalue .* %v, 1$", l):
                yield "the code copied for the environment", lines[:i] + [l[:-1] + "0"] + lines[i + 1:]
    # A slice's copy, element by element.
    if name.startswith("__nurl_clone_sl."):
        for i, l in enumerate(lines):
            if " = phi i64 [ 0, %entry ]" in l:
                yield "the first element passed over", lines[:i] + [l.replace("[ 0,", "[ 1,")] + lines[i + 1:]
            if l.startswith("  store i64 0, ptr %jn"):
                yield "a count of copies there are not", lines[:i] + ["  store i64 1, ptr %jn"] + lines[i + 1:]
            if l.startswith("  call void @nurl_journal_"):
                yield "a line of the journal's gone", lines[:i] + lines[i + 1:]
            if re.match(r"  store .* %cv, ptr %tq", l):
                yield "the element shared for its copy", lines[:i] + [l.replace("%cv", "%ev")] + lines[i + 1:]
    # The journal's slots, written over once a copy is in one (and its registration is made).
    regs = [re.match(r"  call void @nurl_journal_push_drop2\(ptr (%j\w+), ptr (%k\w+), ", l) for l in lines]
    for i, m in enumerate(regs):
        if m and i > 1 and re.match(r"  store (.*) (%\w+), ptr " + re.escape(m.group(1)) + "$", lines[i - 2]):
            ty = re.match(r"  store (.*) (%\w+), ptr ", lines[i - 2]).group(1)
            yield "the flag in the slot of its copy", [
                re.sub(re.escape(m.group(2)) + r"\b", m.group(1), l) if i - 1 <= j <= i else l for j, l in enumerate(lines)]
            yield "a flag let down in the journal", lines[:i + 1] + ["  store i1 false, ptr %s" % m.group(2)] + lines[i + 1:]
            for h in regs[:i]:
                if h and re.match(r"  store " + re.escape(ty) + r" %\w+, ptr " + re.escape(h.group(1)) + "$", lines[regs.index(h) - 2]):
                    yield "a copy in the journal written over", lines[:i + 1] + [
                        lines[i - 2].replace(m.group(1), h.group(1))] + lines[i + 1:]
    if re.match(r"__cenv_o?clone\.", name):
        for i, l in enumerate(lines):
            if re.match(r"  store i1 0, i1\* %nsf\d+$", l):
                yield "a mark let down that is no capture's", (
                    lines[:i] + ["  %nsz = alloca i1", "  store i1 0, i1* %nsz"] + lines[i + 1:])
                yield "a mark not let down", lines[:i] + lines[i + 1:]
                at = re.search(r"i32 0, i32 (\d+)$", lines[i - 1])
                for n in re.findall(r"^  %nsf(\d+) = ", body, re.M):
                    if at and n != at.group(1):
                        yield "the mark of another capture let down", lines[:i - 1] + [
                            lines[i - 1][:at.start(1)] + n] + lines[i:]
        for k in re.findall(r"^  %p(\d+) = getelementptr", body, re.M)[:1]:
            yield "a mark of no capture's for a copy", [l for l in lines[:-3] if not re.search(r"%[pvnew]" + k + r"\b", l)] + [
                "  %nsz = alloca i1", "  store i1 0, i1* %nsz"] + lines[-3:]
    if re.match(r"__cenv_o?clone\.", name):
        for k in re.findall(r"^  %p(\d+) = getelementptr", body, re.M)[:2]:
            yield "capture %s not copied" % k, [l for l in lines if not re.search(r"%%[pvnew]%s\b" % k, l)]


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("ll")
    ap.add_argument("core")
    ap.add_argument("--each", type=int, default=3)
    ap.add_argument("--need", default="", help="families that must be there, by commas")
    a = ap.parse_args()
    cert = os.environ.get("NURL_CERT", "nurl-cert")
    text = open(a.ll, encoding="utf-8", errors="surrogateescape").read()
    fam = collections.defaultdict(list)
    for m in re.finditer(r"^define [^\n]*?@([\w.$]+)\([^\n]*\{\n.*?^\}\n", text, re.M | re.S):
        f = FAMILY.match(m.group(1))
        if f:
            fam[f.group(1) or f.group(2)].append(m)

    bad = tried = 0
    asked = collections.Counter()
    with tempfile.TemporaryDirectory() as tmp:
        path = os.path.join(tmp, "m.ll")

        def ask(name, body, m):
            with open(path, "w", encoding="utf-8", errors="surrogateescape") as fh:
                fh.write(text[:m.start()] + body + text[m.end():])
            run = subprocess.run([cert, "tv", path, "--sums", a.core, "--core", a.core, "--journal", "--fn", name],
                                 capture_output=True, text=True, check=False)
            # (a run with no summary, or that ends in a crash, has said nothing: not that the edit is refused)
            got = re.search(r"^validated (\d+), unsupported \d+, mismatch \d+", run.stdout, re.M)
            # (3: a mismatch among the answers)
            if not got or run.returncode not in (0, 3):
                sys.exit("%s: no answer for %s (exit %d): %s" % (cert, name, run.returncode, run.stderr.strip()[-300:]))
            return got.group(1) == "1"

        for f in sorted(fam):
            for m in fam[f][:a.each]:
                name, body = m.group(1), m.group(0)
                if not ask(name, body, m):
                    # (one with no answer as it is says nothing of its edits)
                    continue
                for what, lines in edits(name, body):
                    tried += 1
                    asked[f] += 1
                    if ask(name, "\n".join(lines), m):
                        print("validated: %s with %s" % (name, what))
                        bad += 1
    for f in filter(None, a.need.split(",")):
        if not asked[f]:
            print("no helper %s in the module that is validated as it is" % f)
            bad += 1
    print("%d helper families, %d edits, %d validated" % (len(fam), tried, bad))
    return 1 if bad or not tried else 0


if __name__ == "__main__":
    sys.exit(main())
