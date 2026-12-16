#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Checks that the integration example of README.md is the text that the tests compile.

The example is the text between the lines `// README-EXAMPLE-BEGIN` and `// README-EXAMPLE-END`
of test/unit/ReadmeExample.t.sol. README.md must contain it, unchanged, inside a Solidity code
block. Exit status 1 otherwise.

Usage:  python tools/check_readme_example.py
"""

import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def main():
    with open(os.path.join(ROOT, "test", "unit", "ReadmeExample.t.sol"), encoding="utf-8") as f:
        source = f.read().replace("\r\n", "\n")
    begin, end = "// README-EXAMPLE-BEGIN\n", "// README-EXAMPLE-END"
    if source.count(begin) != 1 or source.count(end) != 1:
        sys.exit("markers not found exactly once in test/unit/ReadmeExample.t.sol")
    example = source.split(begin)[1].split(end)[0]
    with open(os.path.join(ROOT, "README.md"), encoding="utf-8") as f:
        readme = f.read().replace("\r\n", "\n")
    if "```solidity\n" + example + "```" not in readme:
        sys.exit("README.md does not contain the example of test/unit/ReadmeExample.t.sol unchanged")
    print("README example matches test/unit/ReadmeExample.t.sol (%d lines)" % example.count("\n"))


if __name__ == "__main__":
    main()
