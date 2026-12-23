#!/usr/bin/env python3
"""Build the actual SkyLoopCheck logic against offline socket fixtures."""

import argparse
import os
from pathlib import Path
import re
import shlex
import subprocess
import tempfile


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--cc", help="C compiler or command, default $CC or cc")
    group.add_argument("--zig", metavar="PATH", help="path to a Zig executable")
    args = parser.parse_args()
    if args.zig:
        compiler = [args.zig, "cc"]
    else:
        cc = args.cc or os.environ.get("CC") or "cc"
        compiler = [cc] if Path(cc).is_file() else shlex.split(cc)

    scripts = Path(__file__).resolve().parent
    src = scripts.parent / "Examples" / "CellUseDemo"
    body = (src / "SkyLoopCheck.c").read_text(encoding="utf-8")
    # Supply only the test double's socket types/functions. In particular,
    # these tests must never open real sockets or depend on a live VPN.
    body = re.sub(r"^#include <[^>]+>$", "", body, flags=re.MULTILINE)
    if re.search(r"\b(send|sendto|sendmsg|write|recv|recvfrom|recvmsg)\s*\(", body):
        raise RuntimeError("The local handshake must not send or read payloads")

    with tempfile.TemporaryDirectory(prefix="sky-loop-") as temp:
        work = Path(temp)
        (work / "SkyLoopBody.h").write_text(body, encoding="utf-8")
        program = work / ("check.exe" if os.name == "nt" else "check")
        command = compiler + [
            "-std=c11", "-Wall", "-Wextra", "-Werror", "-O0",
            "-I", str(src), "-I", str(work),
            str(scripts / "test-local-loop.c"), "-o", str(program),
        ]
        subprocess.run(command, check=True)
        subprocess.run([str(program)], check=True, timeout=10)


if __name__ == "__main__":
    main()
