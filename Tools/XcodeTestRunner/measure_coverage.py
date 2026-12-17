#!/usr/bin/env python3
"""2 段階分離方式でローカル実測カバレッジを計測する CLI 入口。使い方は README.md を参照。"""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from xcode_test_runner.coverage_runner import main  # noqa: E402

if __name__ == "__main__":
    sys.exit(main())
