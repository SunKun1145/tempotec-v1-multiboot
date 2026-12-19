#!/bin/sh

SD=/mnt/sd_0
LOG=$SD/boot.log

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >>"$LOG" 2>/dev/null; }

killall    hiby_player    &>/dev/null
killall -9 hiby_player    &>/dev/null

# ---- multi-boot v9 ----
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
TEV=""
for e in /sys/class/input/event*; do
    n=$(cat "$e/device/name" 2>/dev/null)
    case "$n" in
        *eyboard*|*KEY*|*Key*) [ -z "$EV" ] && EV=/dev/input/$(basename "$e") ;;
        *cst*|*och*|*CTP*) [ -z "$TEV" ] && TEV=/dev/input/$(basename "$e") ;;
    esac
done
[ -z "$EV" ] && EV=/dev/input/event0

SEL=""
DEF=""
[ -f "$SD/boot.txt" ] && DEF=$(head -c 32 "$SD/boot.txt" 2>/dev/null | tr -d '\r\n ')

if [ -f "$SD/sonix/rootfs.squashfs" ] || [ -f "$SD/rockbox/rootfs.squashfs" ]; then
    /usr/bin/cmd_jpeg_display /usr/resource/bootmenu.jpg 2>/dev/null
    log "=== boot v12: sel='$SEL' ev=$EV tev=$TEV ==="
    T0=$(date +%s)
    while [ $(( $(date +%s) - T0 )) -lt 3 ] && [ -z "$SEL" ]; do
        rm -f /tmp/k.bin /tmp/t.bin
        /bin/busybox dd if="$EV" bs=16 count=1 of=/tmp/k.bin 2>/dev/null &
        KP=$!
        if [ -n "$TEV" ]; then
            /bin/busybox dd if="$TEV" bs=16 count=1 of=/tmp/t.bin 2>/dev/null &
            TP=$!
        fi
        /bin/busybox usleep 250000
        kill $KP 2>/dev/null
        [ -n "$TEV" ] && kill $TP 2>/dev/null
        if [ -s /tmp/k.bin ]; then
            /bin/busybox dd if=/tmp/k.bin bs=1 skip=8 count=1 of=/tmp/ktype.bin 2>/dev/null
            if cmp -s /tmp/ktype.bin /usr/share/keycodes/type1.bin; then
                /bin/busybox dd if=/tmp/k.bin bs=1 skip=12 count=1 of=/tmp/kval.bin 2>/dev/null
                cmp -s /tmp/kval.bin /usr/share/keycodes/val1.bin && {
                    /bin/busybox dd if=/tmp/k.bin bs=1 skip=10 count=1 of=/tmp/kcode.bin 2>/dev/null
                    if cmp -s /tmp/kcode.bin /usr/share/keycodes/c115.bin; then SEL=stock; log "key: vol+ -> stock"; fi
                    if cmp -s /tmp/kcode.bin /usr/share/keycodes/c114.bin; then SEL=sonix; log "key: vol- -> sonix"; fi
                    if cmp -s /tmp/kcode.bin /usr/share/keycodes/c164.bin && [ -f "$SD/rockbox/rootfs.squashfs" ]; then SEL=rockbox; log "key: play -> rockbox"; fi
                }
            fi
        fi
        if [ -z "$SEL" ] && [ -s /tmp/t.bin ]; then
            B=$(/bin/busybox hexdump -v -e '1/1 "%u\n"' /tmp/t.bin 2>/dev/null | tr '\n' ' ')
            set -- $B
            if [ "${9}" = "3" ] && { [ "${11}" = "1" ] || [ "${11}" = "53" ]; }; then
                Y=$(( ${13} + ${14} * 256 ))
                log "touch: y=$Y"
                if [ "$Y" -ge 50 ] && [ "$Y" -le 250 ]; then
                    if [ "$Y" -lt 115 ]; then SEL=stock
                    elif [ "$Y" -lt 175 ]; then [ -f "$SD/sonix/rootfs.squashfs" ] && SEL=sonix
                    else [ -f "$SD/rockbox/rootfs.squashfs" ] && SEL=rockbox
                    fi
                    [ -n "$SEL" ] && log "touch: -> $SEL"
                fi
            fi
        fi
    done
    log "menu: sel='$SEL'"
fi
[ -z "$SEL" ] && SEL="$DEF"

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

if [ "$SEL" = "rockbox" ] && [ -f "$SD/rockbox/rootfs.squashfs" ]; then
    ROOT="$SD/.rockbox"
    mkdir -p "$ROOT"
    if mount -t squashfs -o ro,loop "$SD/rockbox/rootfs.squashfs" "$ROOT" 2>>"$LOG"; then
        [ -f "$SD/rockbox-config.cfg" ] || : > "$SD/rockbox-config.cfg"
        [ -f "$ROOT/config.cfg" ] && mount --bind "$SD/rockbox-config.cfg" "$ROOT/config.cfg" 2>>"$LOG"
        log "rockbox: mounted, start"
        LD_LIBRARY_PATH="$ROOT" "$ROOT/rockbox.v1" >>"$SD/rockbox.log" 2>&1 &
        RPID=$!
        sleep 15
        if kill -0 "$RPID" 2>/dev/null; then
            log "rockbox: alive, waiting"
            wait "$RPID"
            log "rockbox: exited"
        else
            log "rockbox: died within 15s, fallback"
        fi
        umount "$ROOT" 2>/dev/null
    else
        log "rockbox: mount FAILED"
    fi
elif [ "$SEL" = "sonix" ] && [ -f "$SD/sonix/rootfs.squashfs" ]; then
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
