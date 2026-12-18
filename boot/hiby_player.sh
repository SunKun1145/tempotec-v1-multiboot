#!/bin/sh

SD=/mnt/sd_0
LOG=$SD/boot.log

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >>"$LOG" 2>/dev/null; }

killall    hiby_player    &>/dev/null
killall -9 hiby_player    &>/dev/null

# ---- multi-boot v8 ----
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

EV=""
for e in /sys/class/input/event*; do
    n=$(cat "$e/device/name" 2>/dev/null)
    case "$n" in *eyboard*|*KEY*|*Key*) EV=/dev/input/$(basename "$e"); break ;; esac
done
[ -z "$EV" ] && EV=/dev/input/event0

SEL=""
[ -f "$SD/boot.txt" ] && SEL=$(head -c 32 "$SD/boot.txt" 2>/dev/null | tr -d '\r\n ')

if [ -f "$SD/sonix/rootfs.squashfs" ]; then
    /usr/bin/cmd_jpeg_display /usr/resource/bootmenu.jpg 2>/dev/null
    log "=== boot v8: sel='$SEL' ev=$EV ==="
    T0=$(date +%s)
    while [ $(( $(date +%s) - T0 )) -lt 3 ]; do
        rm -f /tmp/rec.bin
        /bin/busybox timeout 1 dd if="$EV" bs=16 count=1 of=/tmp/rec.bin 2>/dev/null
        [ -s /tmp/rec.bin ] || continue
        /bin/busybox dd if=/tmp/rec.bin bs=1 skip=8 count=1 of=/tmp/t.bin 2>/dev/null
        cmp -s /tmp/t.bin /usr/share/keycodes/type1.bin || continue
        /bin/busybox dd if=/tmp/rec.bin bs=1 skip=12 count=1 of=/tmp/v.bin 2>/dev/null
        cmp -s /tmp/v.bin /usr/share/keycodes/val1.bin || continue
        /bin/busybox dd if=/tmp/rec.bin bs=1 skip=10 count=1 of=/tmp/c.bin 2>/dev/null
        if cmp -s /tmp/c.bin /usr/share/keycodes/c115.bin; then
            SEL=stock; log "key: vol+ -> stock"; break
        fi
        if cmp -s /tmp/c.bin /usr/share/keycodes/c114.bin; then
            SEL=sonix; log "key: vol- -> sonix"; break
        fi
    done
    log "menu: sel='$SEL'"
fi

watch_combo() {
    UP=0; DOWN=0
    while :; do
        rm -f /tmp/w.bin
        /bin/busybox timeout 1 dd if="$EV" bs=16 count=1 of=/tmp/w.bin 2>/dev/null
        [ -s /tmp/w.bin ] || continue
        /bin/busybox dd if=/tmp/w.bin bs=1 skip=8 count=1 of=/tmp/wt.bin 2>/dev/null
        cmp -s /tmp/wt.bin /usr/share/keycodes/type1.bin || continue
        /bin/busybox dd if=/tmp/w.bin bs=1 skip=12 count=1 of=/tmp/wv.bin 2>/dev/null
        /bin/busybox dd if=/tmp/w.bin bs=1 skip=10 count=1 of=/tmp/wc.bin 2>/dev/null
        case "$(base64 < /tmp/wv.bin)" in
            AQ==) VAL=1 ;;
            AA==) VAL=0 ;;
            *) VAL=2 ;;
        esac
        cmp -s /tmp/wc.bin /usr/share/keycodes/c115.bin && UP=$VAL
        cmp -s /tmp/wc.bin /usr/share/keycodes/c114.bin && DOWN=$VAL
        if [ "$UP" = "1" ] && [ "$DOWN" = "1" ]; then
            log "combo: vol+/vol- -> reboot to menu"
            sync
            reboot
            exit 0
        fi
    done
}

if [ -f "$SD/sonix/rootfs.squashfs" ]; then
    watch_combo &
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
