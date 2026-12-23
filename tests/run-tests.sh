#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
CC="${CC:-cc}"
"$CC" -std=c11 -Wall -Wextra -Werror -O2 src/apdcore.c tests/test_apdcore.c -o /tmp/apd-test-$$
/tmp/apd-test-$$
rm -f /tmp/apd-test-$$
