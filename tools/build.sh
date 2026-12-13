#!/bin/sh
# Build the multi-boot firmware from an official TempoTec V1 .upt.
#   ./tools/build.sh /path/to/official_v1.upt /path/to/v1-multiboot.upt
set -e
SRC=$(cd "$(dirname "$0")/.." && pwd)
if [ -z "$1" ] || [ -z "$2" ]; then
    echo "usage: $0 official_v1.upt output_v1.upt" >&2
    exit 1
fi
exec python3 "$SRC/tools/repack.py" --base "$1" --patch "$SRC/boot/patch.sh" --out "$2"
