#!/bin/sh
set -eu
cd "$(dirname "$0")"
sh tests/run-tests.sh
python3 tools/package.py
