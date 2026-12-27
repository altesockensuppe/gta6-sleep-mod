#!/usr/bin/env bash
# Offline tests. LUAU=<path to the luau CLI>, HEAP=<heap.bin> (optional, snapshot from tests/dump_heap.py)
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")/.."
mkdir -p build
for lang in auto en de fr; do      # all tests with CFG.LANG = "auto", the language test with the fixed ones
    { echo "local FORCED = \"$lang\""; cat tests/mock_head.luau
      sed "s/^\( *LANG *= \)\"auto\"/\1\"$lang\"/" scripts/sleep_mod.luau; cat tests/mock_tail.luau; } > "build/test_script_$lang.luau"
    grep -q "^ *LANG *= \"$lang\"" "build/test_script_$lang.luau"
    "${LUAU:-luau}" "build/test_script_$lang.luau"
done
if [[ -n ${HEAP:-} ]]; then
    clang -std=c11 -O1 -g -Wall -Wextra -fsanitize=address,undefined tests/test_sleeprec.c plugin/sleeprec.c -o build/test_sleeprec
    clang -std=c11 -O1 -g -Wall -Wextra -Wno-incompatible-library-redeclaration -Wno-ignored-attributes -fdeclspec -fno-builtin \
        tests/test_plugin.c plugin/sleep_mod.c plugin/sleeprec.c -o build/test_plugin
    clang -std=c11 -O1 -g -Wall -Wextra -DPE_TEST tests/test_plugin.c -o build/test_pe
    build/test_sleeprec "$HEAP"
    build/test_plugin "$HEAP"
    build/test_pe "$HEAP" plugins/sleep_mod.asi
fi
