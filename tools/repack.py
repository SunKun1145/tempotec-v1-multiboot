#!/usr/bin/env python3
"""Rebuild a TempoTec V1 .upt firmware with a patched root filesystem.

Usage:
    repack.py --base official.upt --patch boot/patch.sh --out v1.upt

Pipeline:
    1. extract the ISO (Joliet names) into a work directory
    2. concatenate the rootfs chunks from the MD5 chain
    3. unsquashfs into work/rootfs
    4. run the patch script with cwd=work/rootfs and SRC=<repo root>
    5. mksquashfs (lzo, 128K, all-root)
    6. rewrite ota_update.in, split chunks, rebuild the MD5 manifest
    7. mkisofs -J -r -> the new .upt

Requires: squashfs-tools, genisoimage (or mkisofs), python3.
"""
import argparse
import hashlib
import os
import re
import shutil
import subprocess
import sys

SECTOR = 2048


def die(msg):
    print("error: " + msg, file=sys.stderr)
    sys.exit(1)


def have(cmd):
    return shutil.which(cmd) is not None


def iso_entries(data, extent, size):
    base = extent * SECTOR
    out = []
    i = 0
    while i < size:
        length = data[base + i]
        if length == 0:
            i = (i // SECTOR + 1) * SECTOR
            if i >= size:
                break
            continue
        off = base + i
        ea = int.from_bytes(data[off + 2:off + 6], "little")
        es = int.from_bytes(data[off + 10:off + 14], "little")
        out.append((ea, es, data[off + 25], data[off + 33:off + 33 + data[off + 32]]))
        i += length
    return out


def extract_iso(upt_path, out_dir):
    data = open(upt_path, "rb").read()
    if data[0x8001:0x8006] != b"CD001":
        die("not an ISO 9660 image: " + upt_path)
    svd_root = data[0x8800 + 156:0x8800 + 156 + 34]
    root = (int.from_bytes(svd_root[2:6], "little"),
            int.from_bytes(svd_root[10:14], "little"))

    def walk(extent, size, path):
        os.makedirs(path, exist_ok=True)
        for ea, es, flags, name in iso_entries(data, extent, size):
            if len(name) < 4 or name in (b"\x00", b"\x01"):
                continue
            nm = name.decode("utf-16-be")
            target = os.path.join(path, nm)
            if flags & 2:
                walk(ea, es, target)
            else:
                with open(target, "wb") as f:
                    f.write(data[ea * SECTOR:ea * SECTOR + es])

    walk(root[0], root[1], out_dir)


def read_update(ota_dir):
    text = open(os.path.join(ota_dir, "ota_update.in")).read()
    m = re.search(r"img_name=rootfs\.squashfs\nimg_size=(\d+)\nimg_md5=([0-9a-f]{32})", text)
    if not m:
        die("ota_update.in has no rootfs section")
    return int(m.group(1)), m.group(2)


def reassemble_rootfs(ota_dir, size, md5, out_path):
    manifest_path = os.path.join(ota_dir, "ota_md5_rootfs.squashfs." + md5)
    manifest = [l.strip() for l in open(manifest_path) if l.strip()]
    pre = md5
    data = bytearray()
    for i, expect in enumerate(manifest):
        name = "rootfs.squashfs.%04d.%s" % (i, pre)
        chunk = open(os.path.join(ota_dir, name), "rb").read()
        if hashlib.md5(chunk).hexdigest() != expect:
            die("chunk %d does not match its MD5" % i)
        data += chunk
        pre = expect
    if len(data) != size:
        die("rootfs size mismatch: %d != %d" % (len(data), size))
    if hashlib.md5(data).hexdigest() != md5:
        die("rootfs MD5 mismatch")
    open(out_path, "wb").write(data)


def rebuild_rootfs(ota_dir, rootfs_dir, size, md5):
    img = os.path.join(os.path.dirname(os.path.dirname(ota_dir)), "rootfs-new.squashfs")
    subprocess.run(["mksquashfs", rootfs_dir, img, "-comp", "lzo", "-b", "131072",
                    "-all-root", "-noappend", "-no-progress"], check=True,
                   stdout=subprocess.DEVNULL)
    data = open(img, "rb").read()
    new_md5 = hashlib.md5(data).hexdigest()
    new_size = len(data)

    for name in os.listdir(ota_dir):
        if name.startswith("rootfs.squashfs.") or name.startswith("ota_md5_rootfs.squashfs."):
            os.remove(os.path.join(ota_dir, name))

    pre = new_md5
    lines = []
    for i in range(0, new_size, 524288):
        chunk = data[i:i + 524288]
        name = "rootfs.squashfs.%04d.%s" % (i // 524288, pre)
        with open(os.path.join(ota_dir, name), "wb") as f:
            f.write(chunk)
        h = hashlib.md5(chunk).hexdigest()
        lines.append(h)
        pre = h
    with open(os.path.join(ota_dir, "ota_md5_rootfs.squashfs." + new_md5), "w") as f:
        f.write("".join(l + "\n" for l in lines))

    os.remove(img)

    path = os.path.join(ota_dir, "ota_update.in")
    text = open(path).read()
    text = re.sub(r"(img_name=rootfs\.squashfs\nimg_size=)\d+(\nimg_md5=)[0-9a-f]{32}",
                  lambda m: m.group(1) + str(new_size) + m.group(2) + new_md5, text)
    open(path, "w").write(text)
    print("rootfs: %d bytes, md5 %s, %d chunks" % (new_size, new_md5, len(lines)))


def build_iso(work_dir, out_path):
    if have("mkisofs"):
        tool = "mkisofs"
    elif have("genisoimage"):
        tool = "genisoimage"
    else:
        die("mkisofs/genisoimage not found")
    subprocess.run([tool, "-J", "-r", "-V", "CDROM", "-o", out_path, work_dir + "/"],
                   check=True, stdout=subprocess.DEVNULL)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--base", required=True, help="official .upt of the same firmware version")
    ap.add_argument("--patch", required=True, help="script run inside the extracted rootfs")
    ap.add_argument("--out", required=True)
    ap.add_argument("--keep", action="store_true", help="keep the work directory")
    args = ap.parse_args()

    for tool in ("mksquashfs", "unsquashfs"):
        if not have(tool):
            die(tool + " not found (install squashfs-tools)")

    work = os.path.abspath("repack-work")
    if os.path.exists(work):
        shutil.rmtree(work)
    os.makedirs(work)

    print("[1/6] extracting ISO")
    extract_iso(args.base, os.path.join(work, "iso"))
    ota = os.path.join(work, "iso", "ota_v0")

    print("[2/6] reassembling rootfs")
    size, md5 = read_update(ota)
    image = os.path.join(work, "rootfs.squashfs")
    reassemble_rootfs(ota, size, md5, image)

    print("[3/6] unsquashfs")
    rootfs = os.path.join(work, "rootfs")
    subprocess.run(["unsquashfs", "-f", "-d", rootfs, image], check=True,
                   stdout=subprocess.DEVNULL)

    print("[4/6] patching")
    src = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    env = dict(os.environ, SRC=src)
    subprocess.run(["sh", os.path.abspath(args.patch)], cwd=rootfs, env=env, check=True)

    print("[5/6] mksquashfs + chunking")
    rebuild_rootfs(ota, rootfs, size, md5)

    print("[6/6] mkisofs")
    build_iso(os.path.join(work, "iso"), args.out)

    print("done: " + args.out)
    if not args.keep:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    main()
