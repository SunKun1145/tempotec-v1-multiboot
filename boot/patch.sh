#!/bin/sh
# Runs inside the extracted root filesystem (cwd = rootfs, $SRC = repo root).
set -e
cp "$SRC/boot/hiby_player.sh" usr/bin/hiby_player.sh
chmod 755 usr/bin/hiby_player.sh
cp "$SRC/boot/bootmenu.jpg" usr/resource/bootmenu.jpg

# One-byte reference files used by the boot hook to recognise key events
# (type 1 = EV_KEY, value 1 = press, 115 = volume up, 114 = volume down).
mkdir -p usr/share/keycodes
printf '\001' > usr/share/keycodes/type1.bin
printf '\001' > usr/share/keycodes/val1.bin
printf '\163' > usr/share/keycodes/c115.bin
printf '\162' > usr/share/keycodes/c114.bin
printf '\243' > usr/share/keycodes/c163.bin
printf '\244' > usr/share/keycodes/c164.bin
echo "patched: boot hook, menu image, keycodes"
