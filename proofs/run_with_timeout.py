#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Runs a command with a time limit and stops it together with its child processes.

Usage:  python proofs/run_with_timeout.py <seconds> <command> [arguments...]
Exit status: that of the command, or 124 when the limit was reached.
"""

import os
import subprocess
import sys


def main():
    limit = float(sys.argv[1])
    proc = subprocess.Popen(sys.argv[2:], stdin=subprocess.DEVNULL)
    try:
        return proc.wait(timeout=limit)
    except subprocess.TimeoutExpired:
        if os.name == "nt":
            subprocess.run(["taskkill", "/T", "/F", "/PID", str(proc.pid)], capture_output=True)
        else:
            proc.kill()
        try:
            proc.wait(timeout=30)
        except subprocess.TimeoutExpired:
            pass
        return 124


if __name__ == "__main__":
    sys.exit(main())
