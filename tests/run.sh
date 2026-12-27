#!/usr/bin/env bash
# Offline tests. LUAU=<path to the luau CLI>, HEAP=<heap.bin> (optional, snapshot from tests/dump_heap.py)
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")/.."
mkdir -p build
cat tests/mock_head.luau scripts/sleep_mod.luau tests/mock_tail.luau > build/test_script.luau
"${LUAU:-luau}" build/test_script.luau
if [[ -n ${HEAP:-} ]]; then
    clang -std=c11 -O1 -g -Wall -Wextra -fsanitize=address,undefined tests/test_sleeprec.c plugin/sleeprec.c -o build/test_sleeprec
    clang -std=c11 -O1 -g -Wall -Wextra -Wno-incompatible-library-redeclaration -Wno-ignored-attributes -fdeclspec -fno-builtin \
        tests/test_plugin.c plugin/sleep_mod.c plugin/sleeprec.c -o build/test_plugin
    clang -std=c11 -O1 -g -Wall -Wextra -DPE_TEST tests/test_plugin.c -o build/test_pe
    build/test_sleeprec "$HEAP"
    build/test_plugin "$HEAP"
    build/test_pe "$HEAP" plugins/sleep_mod.asi
fi
