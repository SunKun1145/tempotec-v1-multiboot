#!/bin/sh

SD=/mnt/sd_0
LOG=$SD/boot.log

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >>"$LOG" 2>/dev/null; }

killall    hiby_player    &>/dev/null
killall -9 hiby_player    &>/dev/null

# ---- multi-boot v7 ----
mkdir -p "$SD"
MOUNTED=0
if ! grep -q " $SD " /proc/mounts; then
    for d in /dev/mmcblk0p1 /dev/mmcblk0; do
        for t in auto vfat exfat; do
            if mount -t $t "$d" "$SD" 2>/dev/null; then MOUNTED=1; break; fi
        done
        [ "$MOUNTED" = 1 ] && break
    done
fi

SEL=""
[ -f "$SD/boot.txt" ] && SEL=$(head -c 32 "$SD/boot.txt" 2>/dev/null | tr -d '\r\n ')

if [ -f "$SD/sonix/rootfs.squashfs" ]; then
    for e in /sys/class/input/event*; do
        log "input: $(basename $e) '$(cat $e/device/name 2>/dev/null)'"
    done
    EV=""
    for e in /sys/class/input/event*; do
        n=$(cat "$e/device/name" 2>/dev/null)
        case "$n" in *eyboard*|*KEY*|*Key*) EV=/dev/input/$(basename "$e"); break ;; esac
    done
    if [ -z "$EV" ]; then
        for e in /sys/class/input/event*; do
            n=$(cat "$e/device/name" 2>/dev/null)
            case "$n" in *adc*|*ADC*) EV=/dev/input/$(basename "$e") ;; esac
        done
    fi
    [ -z "$EV" ] && EV=/dev/input/event0
    /usr/bin/cmd_jpeg_display /usr/resource/bootmenu.jpg 2>/dev/null
    log "=== boot v7: sel='$SEL' ev=$EV ==="
    rm -f /tmp/k.bin
    /bin/busybox dd if="$EV" bs=16 count=100000 of=/tmp/k.bin 2>/dev/null &
    DPID=$!
    sleep 3
    kill "$DPID" 2>/dev/null
    SZ=$(wc -c < /tmp/k.bin 2>/dev/null)
    log "key: bytes=${SZ:-0}"
    i=0
    while [ "$i" -lt $(( ${SZ:-0} / 16 )) ]; do
        /bin/busybox dd if=/tmp/k.bin bs=16 skip=$i count=1 of=/tmp/rec.bin 2>/dev/null
        /bin/busybox dd if=/tmp/rec.bin bs=1 skip=8 count=1 of=/tmp/t.bin 2>/dev/null
        if cmp -s /tmp/t.bin /usr/share/keycodes/type1.bin; then
            /bin/busybox dd if=/tmp/rec.bin bs=1 skip=10 count=1 of=/tmp/c.bin 2>/dev/null
            /bin/busybox dd if=/tmp/rec.bin bs=1 skip=12 count=1 of=/tmp/v.bin 2>/dev/null
            log "key: rec=$i code=$(base64 < /tmp/c.bin) val=$(base64 < /tmp/v.bin)"
            if cmp -s /tmp/v.bin /usr/share/keycodes/val1.bin; then
                cmp -s /tmp/c.bin /usr/share/keycodes/c115.bin && SEL=stock
                cmp -s /tmp/c.bin /usr/share/keycodes/c114.bin && SEL=sonix
            fi
        fi
        i=$((i+1))
    done
    log "menu: sel='$SEL'"
fi

if [ "$SEL" = "sonix" ] && [ -f "$SD/sonix/rootfs.squashfs" ]; then
    R=/tmp/sonix
    mkdir -p "$R"
    if mount -t squashfs -o ro,loop "$SD/sonix/rootfs.squashfs" "$R" 2>>"$LOG"; then
        mount -t proc proc "$R/proc" 2>>"$LOG"
        mount -t sysfs sysfs "$R/sys" 2>>"$LOG"
        mount --bind /dev "$R/dev" 2>>"$LOG"
        mount -t tmpfs tmpfs "$R/tmp" 2>>"$LOG"
        mount -t tmpfs tmpfs "$R/run" 2>>"$LOG"
        [ -d /usr/data ] && mount --bind /usr/data "$R/usr/data" 2>>"$LOG"
        mount --bind "$SD" "$R/mnt/sd_0" 2>>"$LOG"
        log "sonix: mounts done, start"
        chroot "$R" /bin/sh -c '/usr/bin/sonix_player >> /mnt/sd_0/sonix.log 2>&1' &
        SPID=$!
        sleep 15
        if kill -0 "$SPID" 2>/dev/null; then
            log "sonix: alive, waiting"
            wait "$SPID"
            log "sonix: exited"
        else
            log "sonix: died within 15s, fallback"
        fi
        umount "$R/mnt/sd_0" 2>/dev/null
        umount "$R/usr/data" 2>/dev/null
        umount "$R/run" 2>/dev/null
        umount "$R/tmp" 2>/dev/null
        umount "$R/dev" 2>/dev/null
        umount "$R/sys" 2>/dev/null
        umount "$R/proc" 2>/dev/null
        umount "$R" 2>/dev/null
    else
        log "sonix: mount FAILED"
    fi
else
    log "boot: stock (sel='$SEL')"
fi
[ "$MOUNTED" = 1 ] && umount "$SD" 2>/dev/null
# ---- end multi-boot ----

if [ -f "/usr/bin/batd" ]; then
killall    batd    &>/dev/null
killall -9 batd    &>/dev/null
/usr/bin/batd -v -s -t5 -o /mnt/sd_0/batlog.txt &
fi

/usr/bin/hiby_player
sleep 1
reboot
