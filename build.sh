#!/usr/bin/env bash
# Builds plugins/sleep_mod.asi (PE32+ x86-64) with LLVM only: clang, lld-link, llvm-dlltool.
# No Windows SDK, no MinGW.
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"
mkdir -p build plugins
llvm-dlltool -m i386:x86-64 -d plugin/kernel32.def -l build/kernel32.lib
CF=(--target=x86_64-pc-windows-msvc -std=c11 -O2 -ffreestanding -fno-builtin -fno-stack-protector
    -fms-extensions -Wall -Wextra -Werror -mno-stack-arg-probe -nostdlibinc)
for f in sleeprec sleep_mod; do clang "${CF[@]}" -c "plugin/$f.c" -o "build/$f.obj"; done
lld-link /dll /noentry /nodefaultlib /machine:x64 /timestamp:0 /dynamicbase /nxcompat /highentropyva \
    /export:vise_plugin_init /export:vise_plugin_shutdown \
    /out:build/sleep_mod.asi build/sleep_mod.obj build/sleeprec.obj build/kernel32.lib
install -m 644 build/sleep_mod.asi plugins/sleep_mod.asi
sha256sum plugins/sleep_mod.asi
