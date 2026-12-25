# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
"""What the tests build with: the NURL that $NURL names, the one of the
checkout the package lies in, or the one that is installed."""
import os
from pathlib import Path
import shutil
import subprocess

PACKAGE = Path(__file__).resolve().parents[1]
CHECKOUT = PACKAGE.parents[1]


def nurl():
    """The command, and what it needs in its environment."""
    named = os.environ.get("NURL")
    if named:
        # (A path is from here; what runs it is somewhere else.)
        return [os.path.abspath(named) if os.sep in named else named], {}
    if (CHECKOUT / "nurl.sh").exists():
        return [str(CHECKOUT / "nurl.sh")], {"NURL_STDLIB": str(CHECKOUT)}
    found = shutil.which("nurl")
    assert found, "no NURL: set $NURL, or install one"
    return [found], {}


def dependencies(where, names):
    """A program's deps/ in `where`: this package, and the ones it needs,
    from beside it or as `nurlpkg install` left them."""
    (where / "deps").mkdir()
    for name in names:
        # (The one package whose directory is not called as it is.)
        beside, own = PACKAGE.parent / {"grpc": "gRPC"}.get(name, name), PACKAGE / "deps" / name
        (where / "deps" / name).symlink_to(PACKAGE if name == "otel" else beside if beside.exists() else own)


def build(source, exe, cwd, env):
    """`source`, built without a warning; $NURL_SAN: with the sanitizers."""
    command, needs = nurl()
    built = subprocess.run([*command, str(source), str(exe)], cwd=cwd, env={**env, **needs}, text=True,
                           capture_output=True, timeout=400)
    if built.returncode or "warning:" in built.stderr:
        raise AssertionError(built.stdout + built.stderr)
