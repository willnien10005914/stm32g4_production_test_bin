#!/usr/bin/env bash
# Build the xu6 image, flash it through ST-LINK, read it back to a bin,
# reboot the EVSPIN32G4, and check the ST-LINK virtual COM port log.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD="$ROOT/build"
LOG="$BUILD/stlink_console.log"
DUMP="$BUILD/xu6_flash_dump.bin"
IMAGE="$BUILD/xu6.bin"
REPORT="$BUILD/preburn_report.txt"
LSUSB_OUT="$BUILD/lsusb.txt"
PROBE_LOG="$BUILD/stlink_probe.txt"
FLASH_ADDR="0x08000000"
USE_DOCKER=0
DOCKER_IMAGE=""

CAP_PID=""

cleanup() {
    if [[ -n "${CAP_PID}" ]] && kill -0 "$CAP_PID" 2>/dev/null; then
        kill "$CAP_PID" >/dev/null 2>&1 || true
        wait "$CAP_PID" >/dev/null 2>&1 || true
    fi
}

trap cleanup EXIT

die() {
    echo "錯誤: $*" >&2
    exit 1
}

say() {
    echo "$*"
}

setup_tools() {
    local gcc_bin toolchain_bin
    shopt -s nullglob
    local cands=("$HOME"/.local/toolchains/xpack-arm-none-eabi-gcc-*/bin)
    shopt -u nullglob
    if [[ ${#cands[@]} -gt 0 ]]; then
        export PATH="${cands[${#cands[@]}-1]}:$PATH"
    fi
    if [[ -d "$HOME/.local/bin" ]]; then
        export PATH="$HOME/.local/bin:$PATH"
    fi
    if [[ -d "$HOME/.local/lib" ]]; then
        export LD_LIBRARY_PATH="$HOME/.local/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
    fi
    gcc_bin="$(command -v arm-none-eabi-gcc || true)"
    if [[ -z "$gcc_bin" ]]; then
        die "找不到 arm-none-eabi-gcc。請把工具鏈的 bin 目錄加到 PATH。"
    fi
    toolchain_bin="$(dirname "$(readlink -f "$gcc_bin")")"
    export PATH="$toolchain_bin:$PATH"
    command -v arm-none-eabi-size >/dev/null 2>&1 || die "找不到 arm-none-eabi-size"
    command -v arm-none-eabi-objcopy >/dev/null 2>&1 || die "找不到 arm-none-eabi-objcopy"
    command -v st-flash >/dev/null 2>&1 || die "找不到 st-flash"
    command -v st-info >/dev/null 2>&1 || die "找不到 st-info"
    ST_FLASH="$(command -v st-flash)"
    ST_INFO="$(command -v st-info)"
    TOOLCHAIN_BIN="$toolchain_bin/"
    if command -v docker >/dev/null 2>&1; then
        if docker image inspect ubuntu:24.04 >/dev/null 2>&1; then
            DOCKER_IMAGE="ubuntu:24.04"
        fi
    fi
}

st() {
    if [[ "$USE_DOCKER" -eq 1 ]]; then
        docker run --rm --privileged --network host -v /:/host "$DOCKER_IMAGE" \
            chroot /host /bin/bash -c 'umask 022; exec "$@"' bash \
            /usr/bin/env \
            LD_LIBRARY_PATH="${LD_LIBRARY_PATH:-}" \
            HOME="$HOME" \
            "$@"
    else
        "$@"
    fi
}

# st-flash runs as root inside Docker, so a dump it creates is not readable
# by the account that later runs cmp.
own_file() {
    local path="$1"
    [[ -e "$path" ]] || return 0
    if [[ "$(stat -c %u "$path")" == "$(id -u)" ]]; then
        chmod u+r "$path" || true
        return 0
    fi
    if [[ "$USE_DOCKER" -eq 1 && -n "$DOCKER_IMAGE" ]]; then
        docker run --rm --privileged --network host -v /:/host "$DOCKER_IMAGE" \
            chroot /host chown "$(id -u):$(id -g)" "$path"
        chmod 644 "$path"
    fi
}

check_lsusb() {
    local line
    lsusb | tee "$LSUSB_OUT"
    line="$(grep -E '0483:374b' "$LSUSB_OUT" || true)"
    if [[ -z "$line" ]]; then
        echo "錯誤: lsusb 沒有 ST-LINK/V2.1 (0483:374b)。" >&2
        exit 2
    fi
    say "ST-LINK: $line"
    if grep -q 'Bus 003 Device 033: ID 0483:374b STMicroelectronics ST-LINK/V2.1' "$LSUSB_OUT"; then
        say "lsusb 與指定裝置列舉一致: Bus 003 Device 033: ID 0483:374b STMicroelectronics ST-LINK/V2.1"
    fi
}

unmount_stlink_disk() {
    local details dir src
    shopt -s nullglob
    for details in /media/*/*/DETAILS.TXT /run/media/*/*/DETAILS.TXT; do
        if ! grep -q '^Version:' "$details" 2>/dev/null; then
            continue
        fi
        dir="$(dirname "$details")"
        src="$(findmnt -n -o SOURCE --target "$dir" 2>/dev/null || true)"
        if [[ -n "$src" ]]; then
            say "卸除 ST-LINK 虛擬磁碟 $src ($dir)，以便切換到 SWD。"
            udisksctl unmount -b "$src" >/dev/null 2>&1 || umount "$dir" >/dev/null 2>&1 || true
        fi
    done
    shopt -u nullglob
}

explain_no_target() {
    local mv=""
    say "ST-LINK 已連線，但無法讓目標 MCU 進入 SWD。"
    if [[ -x "$BUILD/target_voltage" ]]; then
        set +e
        mv="$(st "$BUILD/target_voltage" 2>/dev/null | tail -n 1)"
        set -e
        if [[ "$mv" =~ ^[0-9]+$ ]]; then
            say "ST-LINK 量到的目標電壓: ${mv} mV"
            if [[ "$mv" -lt 500 ]]; then
                say "目標電壓遠低於 3.3 V。EVSPIN32G4 的 USB 只供應板載 ST-LINK；STSPIN32G4 要由 CON2 的直流電源供電（UM2850 規格為 10 V 到 75 V）。MCU 未上電時無法燒錄，也沒有 ST-LINK console 日誌。"
                say "這是馬達功率板，供電與量測請依照 UM2850 的安全規定。功率級上電後 USB 與電腦之間沒有隔離。"
            fi
        fi
    fi
}

maybe_build_voltage_tool() {
    local inc="" build_inc="" libinc=""
    if [[ -f "$HOME/.local/src/stlink/inc/stlink.h" ]]; then
        inc="$HOME/.local/src/stlink/inc"
        build_inc="$HOME/.local/src/stlink/build/inc"
        libinc="$HOME/.local/src/stlink/src/stlink-lib"
    elif [[ -f /usr/include/stlink.h ]]; then
        inc="/usr/include"
        build_inc="/usr/include"
        libinc="/usr/include"
    else
        return 0
    fi
    gcc -O2 \
        -I/usr/include/libusb-1.0 \
        -I"$inc" -I"$build_inc" -I"$libinc" \
        "$ROOT/scripts/target_voltage.c" \
        -L"$HOME/.local/lib" -lstlink -lusb-1.0 \
        -o "$BUILD/target_voltage" || true
}

probe_target() {
    local probe_rc=0
    set +e
    st "$ST_INFO" --probe >"$PROBE_LOG" 2>&1
    probe_rc=$?
    set -e
    if grep -q -E 'access error|requires write access|Could not open USB' "$PROBE_LOG"; then
        if [[ -z "$DOCKER_IMAGE" ]]; then
            echo "錯誤: 沒有權限開啟 ST-LINK USB 裝置，而且沒有可用的本機 Docker 映像。" >&2
            cat "$PROBE_LOG" >&2
            exit 2
        fi
        say "目前的使用者無法寫入 ST-LINK USB 節點，改以 Docker 執行 st-flash / st-info。"
        USE_DOCKER=1
        set +e
        st "$ST_INFO" --probe >"$PROBE_LOG" 2>&1
        probe_rc=$?
        set -e
    fi
    cat "$PROBE_LOG"
    if grep -q 'Failed to enter SWD mode' "$PROBE_LOG" || grep -E -q 'chipid:[[:space:]]+0x000' "$PROBE_LOG"; then
        explain_no_target
        exit 2
    fi
    if [[ "$probe_rc" -ne 0 ]]; then
        echo "錯誤: st-info --probe 失敗。" >&2
        exit 2
    fi
}

capture_then_program() {
    local port size read_size
    port="$(ls -1 /dev/serial/by-id/usb-STMicroelectronics_STM32_STLink_*-if02 2>/dev/null | head -n 1 || true)"
    if [[ -z "$port" ]]; then
        die "找不到 ST-LINK 虛擬序列埠 (usb-STMicroelectronics_STM32_STLink_*-if02)。"
    fi
    say "ST-LINK console: $port"
    : >"$LOG"
    python3 "$ROOT/scripts/capture_console.py" "$port" "$LOG" 25 &
    CAP_PID=$!
    sleep 0.4

    say "燒錄 $IMAGE 到 $FLASH_ADDR"
    if ! st "$ST_FLASH" --reset --freq=480 write "$IMAGE" "$FLASH_ADDR"; then
        say "一般連線失敗，改以 connect-under-reset 再試一次。"
        st "$ST_FLASH" --reset --connect-under-reset --freq=100 write "$IMAGE" "$FLASH_ADDR"
    fi

    size="$(stat -c %s "$IMAGE")"
    read_size=$(( (size + 3) & ~3 ))
    say "讀回 ${read_size} bytes 到 $DUMP"
    st "$ST_FLASH" --freq=480 read "$DUMP" "$FLASH_ADDR" "$read_size"
    own_file "$DUMP"
    if [[ ! -r "$DUMP" ]]; then
        die "無法讀取 $DUMP"
    fi
    if ! cmp -n "$size" -s "$IMAGE" "$DUMP"; then
        die "讀回的 bin 與燒錄檔前 ${size} bytes 不一致。"
    fi
    say "讀回比對通過（${size} bytes）。"

    say "重置 EVK，等待 ST-LINK console 日誌。"
    st "$ST_FLASH" --freq=480 reset
    sleep 5
    kill "$CAP_PID" >/dev/null 2>&1 || true
    wait "$CAP_PID" >/dev/null 2>&1 || true
    CAP_PID=""
}

main() {
    mkdir -p "$BUILD"
    setup_tools
    say "== lsusb =="
    check_lsusb
    say "== 建置 =="
    make -C "$ROOT" all TOOLCHAIN="$TOOLCHAIN_BIN"
    [[ -f "$IMAGE" ]] || die "沒有產生 $IMAGE"
    maybe_build_voltage_tool
    unmount_stlink_disk
    say "== 偵測目標 =="
    probe_target
    say "== 燒錄、讀回、重置、讀 console =="
    capture_then_program
    say "== 檢查 xu6 與晶片資訊 =="
    set +e
    python3 "$ROOT/scripts/check_console.py" "$LOG" "$REPORT"
    local check_rc=$?
    set -e
    {
        echo "---- lsusb ----"
        cat "$LSUSB_OUT"
        echo "---- console ----"
        cat "$REPORT"
    } >"$BUILD/preburn_report_full.txt"
    mv "$BUILD/preburn_report_full.txt" "$REPORT"
    say "報告: $REPORT"
    say "console 原始日誌: $LOG"
    say "讀回 bin: $DUMP"
    exit "$check_rc"
}

main "$@"
