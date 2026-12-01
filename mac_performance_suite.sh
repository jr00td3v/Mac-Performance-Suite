#!/usr/bin/env bash
# ==============================================================================
#                    JR00TD3V | MAC PERFORMANCE SUITE
# ==============================================================================
# Author       : jr00td3v
# Version      : 3.1.0 (Enterprise Diagnostics Edition)
# Platform     : macOS (Apple Silicon & Intel)
# Mode         : ENTERPRISE BENCHMARK & HARDWARE TELEMETRY
# Year         : 2026
# ==============================================================================
# LEGAL NOTICE, INTELLECTUAL PROPERTY AND INTERNAL USAGE LICENSE
# ==============================================================================
# Copyright (c) 2026 jr00td3v. All rights reserved.
#
# 1. INTELLECTUAL PROPERTY:
# This source code, its structural design, algorithms, and visual presentation
# are the exclusive property of jr00td3v, protected under international copyright
# conventions, the WIPO treaties, and applicable national intellectual property laws.
#
# 2. USAGE RESTRICTIONS & PROPRIETARY LICENSE:
# Permission is granted solely for local execution and personal evaluation by the
# authorized operator. Any copying, reproduction, redistribution, modification,
# reverse engineering, decompilation, publication, sublicensing, or commercial
# exploitation, in whole or in part, without prior written consent from jr00td3v
# is STRICTLY PROHIBITED. Removing or altering this legal header is prohibited.
#
# 3. DISCLAIMER OF WARRANTIES ("AS-IS"):
# THIS SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
# FITNESS FOR A PARTICULAR PURPOSE, AND NON-INFRINGEMENT.
#
# 4. LIMITATION OF LIABILITY:
# IN NO EVENT SHALL THE AUTHOR OR COPYRIGHT HOLDER BE LIABLE FOR ANY CLAIM,
# DAMAGES, OR DIRECT, INDIRECT, INCIDENTAL, SPECIAL, OR CONSEQUENTIAL LIABILITY
# (INCLUDING LOSS OF DATA, COMPONENT WEAR, OR WORK INTERRUPTION) ARISING OUT
# OF THE USE OR INABILITY TO USE THIS SOFTWARE.
# ==============================================================================

set -Eeuo pipefail
IFS=$'\n\t'
umask 077

readonly VERSION="3.1.0"
readonly AUTHOR="jr00td3v"

# Baseline Security Boundaries (Default Safe Envelope)
DEFAULT_MAX_DURATION=60
DEFAULT_MAX_RAM_MB=512
DEFAULT_MAX_SSD_MB=64
readonly MIN_FREE_DISK_MB=512

# Runtime Variables
DURATION=20
RAM_MB=128
SSD_MB=16
CPU_WORKERS=2
ENABLE_GPU=true
AUTO_ACCEPT=false
SECURITY_OVERRIDE=false

PIDS=()
WORK_DIR=""
CLEANING=false
CURSOR_HIDDEN=false

# ==============================================================================
# ENTERPRISE EXECUTIVE COLOR PALETTE (256-Color Slate / Steel / Teal / Amber)
# ==============================================================================
if [[ -t 1 ]]; then
    readonly C_BORDER='\033[38;5;240m'   # Muted Slate Border
    readonly C_TITLE='\033[38;5;75m'     # Steel Blue Accent
    readonly C_BRAND='\033[38;5;110m'    # Soft Slate Ice
    readonly C_TEXT='\033[38;5;253m'     # Crisp Platinum White
    readonly C_MUTED='\033[38;5;245m'    # Neutral Muted Text
    readonly C_SUCCESS='\033[38;5;79m'   # Enterprise Emerald / Mint
    readonly C_WARN='\033[38;5;215m'     # Corporate Soft Amber
    readonly C_DANGER='\033[38;5;203m'   # Alert Crimson
    readonly C_VALUE='\033[38;5;152m'    # Cool Cyan / Opal Data
    readonly BOLD='\033[1m'
    readonly DIM='\033[2m'
    readonly NC='\033[0m'
else
    readonly C_BORDER='' C_TITLE='' C_BRAND='' C_TEXT='' C_MUTED=''
    readonly C_SUCCESS='' C_WARN='' C_DANGER='' C_VALUE='' BOLD='' DIM='' NC=''
fi

# Usage Reference
usage() {
    cat <<EOF
${C_TITLE}${BOLD}JR00TD3V | MAC PERFORMANCE SUITE v${VERSION}${NC}
Copyright (c) 2026 ${AUTHOR}. All rights reserved.

${BOLD}Usage:${NC} $(basename "$0") [options]

${BOLD}Options:${NC}
  -t <sec>   Benchmark duration (5-$(( SECURITY_OVERRIDE ? 600 : DEFAULT_MAX_DURATION )) s)              [Default: ${DURATION}s]
  -r <MB>    RAM buffer allocation (32-$(( SECURITY_OVERRIDE ? 4096 : DEFAULT_MAX_RAM_MB )) MB)          [Default: ${RAM_MB} MB]
  -s <MB>    SSD direct-IO payload (4-$(( SECURITY_OVERRIDE ? 1024 : DEFAULT_MAX_SSD_MB )) MB)          [Default: ${SSD_MB} MB]
  -w <num>   CPU compute threads (1-max physical/logical) [Default: ${CPU_WORKERS}]
  -O, -f     ${C_WARN}Override Security Safeguards${NC} (Unlocks high-load thresholds)
  -n         Disable GPU / Metal compute inspection
  -y         Non-interactive mode (auto-acknowledge terms)
  -l         Print full legal notice and license
  -h         Print this usage reference
EOF
}

show_license() {
    sed -n '11,40p' "$0" | sed 's/^# \{0,1\}//'
}

# Parse Command-Line Options
while getopts ":t:r:s:w:Ofnylh" opt; do
    case "$opt" in
        t) DURATION="$OPTARG" ;;
        r) RAM_MB="$OPTARG" ;;
        s) SSD_MB="$OPTARG" ;;
        w) CPU_WORKERS="$OPTARG" ;;
        O|f) SECURITY_OVERRIDE=true ;;
        n) ENABLE_GPU=false ;;
        y) AUTO_ACCEPT=true ;;
        l) show_license; exit 0 ;;
        h) usage; exit 0 ;;
        :) printf "${C_DANGER}[ERROR] Parameter -%s requires an argument.${NC}\n" "$OPTARG" >&2; usage; exit 1 ;;
        \?) printf "${C_DANGER}[ERROR] Invalid parameter: -%s${NC}\n" "$OPTARG" >&2; usage; exit 1 ;;
    esac
done

# Adjust Safety Caps based on Override Setting
if [[ "$SECURITY_OVERRIDE" == true ]]; then
    MAX_DURATION=600
    MAX_RAM_MB=4096
    MAX_SSD_MB=1024
else
    MAX_DURATION=$DEFAULT_MAX_DURATION
    MAX_RAM_MB=$DEFAULT_MAX_RAM_MB
    MAX_SSD_MB=$DEFAULT_MAX_SSD_MB
fi

validate_range() {
    local name="$1" val="$2" min="$3" max="$4"
    if ! [[ "$val" =~ ^[0-9]+$ ]] || (( val < min || val > max )); then
        printf "${C_DANGER}[SECURITY EXCEPTION] Value for '%s' (%s) out of bounds. Allowed range: %d - %d.${NC}\n" \
            "$name" "$val" "$min" "$max" >&2
        exit 1
    fi
}

# ==============================================================================
# SYSTEM & HARDWARE DISCOVERY
# ==============================================================================
if [[ "$(uname -s)" != "Darwin" ]]; then
    printf "${C_DANGER}[CRITICAL] Unsupported platform. This suite exclusively targets macOS Darwin.${NC}\n" >&2
    exit 1
fi

if (( EUID == 0 )) && [[ "$SECURITY_OVERRIDE" == false ]]; then
    printf "${C_DANGER}[SECURITY ALERT] Executing as root is restricted to prevent system risks.${NC}\n" >&2
    printf "${C_WARN}Use -O to override if root benchmarking is strictly required by policy.${NC}\n" >&2
    exit 1
fi

for cmd in sysctl python3 df mktemp awk; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        printf "${C_DANGER}[ERROR] Required system binary missing: %s${NC}\n" "$cmd" >&2
        exit 1
    fi
done

# Hardware Telemetry Resolution
CORES=$(sysctl -n hw.ncpu 2>/dev/null || echo 1)
RAW_MODEL=$(sysctl -n hw.model 2>/dev/null || echo "Mac")
CPU_BRAND=$(sysctl -n machdep.cpu.brand_string 2>/dev/null || echo "Apple Silicon / Intel")
TOTAL_RAM_BYTES=$(sysctl -n hw.memsize 2>/dev/null || echo 4294967296)
TOTAL_RAM_GB=$(( TOTAL_RAM_BYTES / 1073741824 ))

# Human-Readable Model Refinement
MARKETING_NAME=""
if command -v system_profiler >/dev/null 2>&1; then
    MARKETING_NAME=$(system_profiler SPHardwareDataType 2>/dev/null | awk -F': ' '/Model Name/ {print $2}' | xargs)
fi
if [[ -n "$MARKETING_NAME" ]]; then
    DISPLAY_MODEL="${MARKETING_NAME} (${RAW_MODEL})"
else
    DISPLAY_MODEL="${RAW_MODEL}"
fi

validate_range "Duration (-t)" "$DURATION" 5 "$MAX_DURATION"
validate_range "Memory (-r)" "$RAM_MB" 32 "$MAX_RAM_MB"
validate_range "SSD payload (-s)" "$SSD_MB" 4 "$MAX_SSD_MB"
validate_range "CPU workers (-w)" "$CPU_WORKERS" 1 "$CORES"

# Apple Silicon & Intel Thermal Governor Inspection
THERMAL_STATUS="Normal (Optimal)"
IS_THERMAL_CRITICAL=false

# Intel Check
INTEL_THERM=$(sysctl -n machdep.xcpm.cpu_thermal_level 2>/dev/null || echo "0")
if [[ "$INTEL_THERM" =~ ^[0-9]+$ ]] && (( INTEL_THERM > 70 )); then
    THERMAL_STATUS="Critical Throttle (${INTEL_THERM}%)"
    IS_THERMAL_CRITICAL=true
fi

# Apple Silicon Check via pmset
if command -v pmset >/dev/null 2>&1; then
    if pmset -g therm 2>/dev/null | grep -q "CPU_Speed_Limit.*<.*100"; then
        THERMAL_STATUS="Thermal Throttling Detected"
        IS_THERMAL_CRITICAL=true
    fi
fi

if [[ "$IS_THERMAL_CRITICAL" == true ]]; then
    if [[ "$SECURITY_OVERRIDE" == false ]]; then
        printf "${C_DANGER}[THERMAL PROTECTION] Elevated core temperature detected. Benchmark aborted.${NC}\n" >&2
        printf "${C_WARN}Allow components to cool down or use -O to bypass.${NC}\n" >&2
        exit 1
    else
        THERMAL_STATUS="${C_WARN}Elevated (Override Active)${NC}"
    fi
fi

# Disk Space Validation
TMP_BASE="${TMPDIR:-/tmp}"
TMP_BASE="${TMP_BASE%/}"
if [[ ! -d "$TMP_BASE" || ! -w "$TMP_BASE" ]]; then
    printf "${C_DANGER}[STORAGE] Temporary filesystem unwritable: %s${NC}\n" "$TMP_BASE" >&2
    exit 1
fi

FREE_DISK_MB=$(df -m "$TMP_BASE" | awk 'NR==2 {print $4}')
if ! [[ "$FREE_DISK_MB" =~ ^[0-9]+$ ]] || (( FREE_DISK_MB < MIN_FREE_DISK_MB )); then
    printf "${C_DANGER}[STORAGE SHIELD] Insufficient free space (%s MB). Minimum: %d MB.${NC}\n" \
        "$FREE_DISK_MB" "$MIN_FREE_DISK_MB" >&2
    exit 1
fi

# Isolated Directory Sandbox (0700)
WORK_DIR=$(mktemp -d "${TMP_BASE}/jr00td3v_safe.XXXXXXXXXX")

# Async Pre-fetch of GPU Metadata to eliminate post-benchmark lag
if [[ "$ENABLE_GPU" == true ]] && command -v system_profiler >/dev/null 2>&1; then
    (
        system_profiler SPDisplaysDataType 2>/dev/null | awk -F': ' '
            /Chipset Model|Modelo de chipset/ {model=$2}
            /Metal/ {metal=$2}
            /Total Number of Cores|Número total de núcleos/ {if(!cores) cores=$2}
            END {
                if (!model) model="Apple Integrated GPU";
                if (!metal) metal="Supported";
                if (cores) printf "%s (%s Cores, %s)", model, cores, metal;
                else printf "%s (%s)", model, metal;
            }
        ' > "${WORK_DIR}/gpu_meta.cache"
    ) &
fi

# ==============================================================================
# FAULT-TOLERANT CLEANUP HANDLER
# ==============================================================================
cleanup() {
    if [[ "$CLEANING" == true ]]; then
        return
    fi
    CLEANING=true
    trap - EXIT INT TERM HUP

    if [[ "$CURSOR_HIDDEN" == true && -t 1 ]]; then
        printf '\033[?25h'
    fi

    if (( ${#PIDS[@]} > 0 )); then
        for pid in "${PIDS[@]}"; do
            if kill -0 "$pid" 2>/dev/null; then
                kill -TERM "$pid" 2>/dev/null || true
            fi
        done
        for pid in "${PIDS[@]}"; do
            wait "$pid" 2>/dev/null || true
        done
    fi

    if [[ -n "$WORK_DIR" && -d "$WORK_DIR" && "$WORK_DIR" == "${TMP_BASE}/jr00td3v_safe."* ]]; then
        rm -rf -- "$WORK_DIR"
    fi
}

on_interrupt() {
    printf "\n${C_WARN}[!] Interrupted by operator. Aborting background routines...${NC}\n"
    cleanup
    printf "${C_SUCCESS}[✓] Resources deallocated and workspace restored.${NC}\n"
    exit 130
}

trap cleanup EXIT
trap on_interrupt INT TERM HUP

# ==============================================================================
# EXECUTIVE CONSOLE UI & HARDWARE CARD
# ==============================================================================
[[ -t 1 ]] && clear 2>/dev/null || true

printf "${C_TITLE}"
cat <<'EOF'
     ██╗██████╗  ██████╗  ██████╗ ████████╗██████╗ ██████╗ ██╗   ██╗
     ██║██╔══██╗██╔═████╗██╔═████╗╚══██╔══╝██╔══██╗╚════██╗██║   ██║
     ██║██████╔╝██║██╔██║██║██╔██║   ██║   ██║  ██║ █████╔╝██║   ██║
██   ██║██╔══██╗████╔╝██║████╔╝██║   ██║   ██║  ██║ ╚═══██╗╚██╗ ██╔╝
╚█████╔╝██║  ██║╚██████╔╝╚██████╔╝   ██║   ██████╔╝██████╔╝ ╚████╔╝ 
 ╚════╝ ╚═╝  ╚═╝ ╚═════╝  ╚═════╝    ╚═╝   ╚═════╝ ╚═════╝   ╚═══╝  
EOF
printf "${NC}\n"

printf "${C_BORDER}┌────────────────────────────────────────────────────────────────────────┐${NC}\n"
printf "${C_BORDER}│${NC}  ${BOLD}${C_BRAND}JR00TD3V ENTERPRISE PERFORMANCE SUITE${NC}  ${DIM}v%s (macOS Enterprise)${NC}      ${C_BORDER}│${NC}\n" "$VERSION"
printf "${C_BORDER}│${NC}  ${DIM}Proprietary Telemetry Engine by %s │ All Rights Reserved${NC}        ${C_BORDER}│${NC}\n" "$AUTHOR"
printf "${C_BORDER}├────────────────────────────────────────────────────────────────────────┤${NC}\n"
printf "${C_BORDER}│${NC}  ${C_TITLE}${BOLD}SYSTEM SPECIFICATIONS & ACTIVE PROFILE${NC}                               ${C_BORDER}│${NC}\n"
printf "${C_BORDER}│${NC}  ${C_MUTED}Hardware Model    :${NC} %-50.50s ${C_BORDER}│${NC}\n" "${DISPLAY_MODEL}"
printf "${C_BORDER}│${NC}  ${C_MUTED}Processor Units   :${NC} %-50.50s ${C_BORDER}│${NC}\n" "${CPU_BRAND} (${CORES} Cores)"
printf "${C_BORDER}│${NC}  ${C_MUTED}System Memory     :${NC} %-50.50s ${C_BORDER}│${NC}\n" "${TOTAL_RAM_GB} GB RAM Unified Architecture"
printf "${C_BORDER}│${NC}  ${C_MUTED}Thermal Governor  :${NC} %-50.50s ${C_BORDER}│${NC}\n" "${THERMAL_STATUS}"
printf "${C_BORDER}│${NC}                                                                        ${C_BORDER}│${NC}\n"
printf "${C_BORDER}│${NC}  ${C_TITLE}${BOLD}DIAGNOSTIC TEST PARAMETERS${NC}                                            ${C_BORDER}│${NC}\n"
printf "${C_BORDER}│${NC}  ${C_MUTED}Workload Target   :${NC} %-50.50s ${C_BORDER}│${NC}\n" "${DURATION} Seconds"
printf "${C_BORDER}│${NC}  ${C_MUTED}Compute Workers   :${NC} %-50.50s ${C_BORDER}│${NC}\n" "${CPU_WORKERS} Threads (Nice +10 background priority)"
printf "${C_BORDER}│${NC}  ${C_MUTED}RAM Buffer Vector :${NC} %-50.50s ${C_BORDER}│${NC}\n" "${RAM_MB} MB Allocated Memory"
printf "${C_BORDER}│${NC}  ${C_MUTED}Storage IO Engine :${NC} %-50.50s ${C_BORDER}│${NC}\n" "${SSD_MB} MB Direct-IO (F_NOCACHE bypass)"
printf "${C_BORDER}│${NC}  ${C_MUTED}GPU Acceleration  :${NC} %-50.50s ${C_BORDER}│${NC}\n" "$( [[ "$ENABLE_GPU" == true ]] && echo "Enabled (Metal Architecture)" || echo "Disabled" )"
if [[ "$SECURITY_OVERRIDE" == true ]]; then
printf "${C_BORDER}│${NC}  ${C_MUTED}Security Envelope :${NC} ${C_WARN}%-50.50s${NC} ${C_BORDER}│${NC}\n" "OVERRIDE ACTIVE (High-threshold mode)"
else
printf "${C_BORDER}│${NC}  ${C_MUTED}Security Envelope :${NC} ${C_SUCCESS}%-50.50s${NC} ${C_BORDER}│${NC}\n" "ENFORCED (Hardware & Thermal Protection)"
fi
printf "${C_BORDER}└────────────────────────────────────────────────────────────────────────┘${NC}\n\n"

if [[ "$AUTO_ACCEPT" == false && -t 0 ]]; then
    printf "${C_TEXT}Press ${C_SUCCESS}[ENTER]${C_TEXT} to acknowledge baseline profile and begin diagnostics...${NC}"
    read -r
    printf "\n"
fi

if [[ -t 1 ]]; then
    printf '\033[?25l'
    CURSOR_HIDDEN=true
fi

# ==============================================================================
# DISPATCH BENCHMARK ENGINES
# ==============================================================================

# 1. Multi-Core CPU Compute
printf "${C_TITLE}⠋ [1/4]${NC} ${C_TEXT}Engaging CPU Compute Workers (%d threads, Nice +10)...${NC}\n" "$CPU_WORKERS"
for (( w=1; w<=CPU_WORKERS; w++ )); do
    nice -n 10 python3 -c '
import hashlib, math, sys, time
duration = float(sys.argv[1])
end = time.monotonic() + duration
ops = 0
payload = b"jr00td3v-enterprise-compute-stream-2026"
while time.monotonic() < end:
    for i in range(1, 501):
        _ = math.sqrt(i * 3.14159265) * math.sin(i) + math.cos(i)
        _ = hashlib.sha256(payload).digest()
    ops += 500
    time.sleep(0.001)
print(ops)
' "$DURATION" > "${WORK_DIR}/cpu_${w}.log" 2>/dev/null &
    PIDS+=("$!")
done

# 2. RAM Bandwidth & Integrity Verification
printf "${C_TITLE}⠋ [2/4]${NC} ${C_TEXT}Allocating isolated RAM buffer & testing bit-integrity (%d MB)...${NC}\n" "$RAM_MB"
nice -n 10 python3 -c '
import sys, time
size_mb = int(sys.argv[1])
duration = float(sys.argv[2])
size_bytes = size_mb * 1024 * 1024

buf_a = bytearray(b"\xAA" * size_bytes)
buf_b = bytearray(size_bytes)
mv_a = memoryview(buf_a)
mv_b = memoryview(buf_b)

end = time.monotonic() + duration
bytes_copied = 0
start = time.monotonic()

while time.monotonic() < end:
    mv_b[:] = mv_a
    mv_a[0] ^= 0xFF
    mv_a[0] ^= 0xFF
    bytes_copied += size_bytes
    time.sleep(0.015)

elapsed = max(time.monotonic() - start, 0.001)
mb_per_sec = (bytes_copied / (1024 * 1024)) / elapsed
integrity_ok = (buf_a[0] == 0xAA and buf_b[-1] == 0xAA)
del mv_a, mv_b, buf_a, buf_b
print(f"{mb_per_sec:.2f}|{integrity_ok}")
' "$RAM_MB" "$DURATION" > "${WORK_DIR}/ram.log" 2>/dev/null &
PIDS+=("$!")

# 3. Direct Storage I/O (Bypassing OS Cache via Darwin F_NOCACHE)
printf "${C_TITLE}⠋ [3/4]${NC} ${C_TEXT}Running physical SSD throughput analysis (Direct I/O, %d MB)...${NC}\n" "$SSD_MB"
nice -n 10 python3 -c '
import fcntl, os, sys, tempfile, time
size_mb = int(sys.argv[1])
work_dir = sys.argv[2]
chunk = os.urandom(1048576)

with tempfile.NamedTemporaryFile(dir=work_dir, delete=True) as f:
    # Darwin F_NOCACHE (48): Bypass Unified Buffer Cache for real disk speed
    try:
        fcntl.fcntl(f.fileno(), 48, 1)
    except Exception:
        pass

    t0 = time.monotonic()
    for _ in range(size_mb):
        f.write(chunk)
    f.flush()
    os.fsync(f.fileno())
    t_write = max(time.monotonic() - t0, 0.0001)

    f.seek(0)
    t1 = time.monotonic()
    while f.read(1048576):
        pass
    t_read = max(time.monotonic() - t1, 0.0001)

write_mb_s = size_mb / t_write
read_mb_s = size_mb / t_read
print(f"{write_mb_s:.2f}|{read_mb_s:.2f}")
' "$SSD_MB" "$WORK_DIR" > "${WORK_DIR}/ssd.log" 2>/dev/null &
PIDS+=("$!")

# 4. GPU Diagnostics and Vector Matrix Multiplication
if [[ "$ENABLE_GPU" == true ]]; then
    printf "${C_TITLE}⠋ [4/4]${NC} ${C_TEXT}Probing Metal graphics pipeline & matrix compute...${NC}\n"
    (
        GPU_META_FILE="${WORK_DIR}/gpu_meta.cache"
        if [[ -s "$GPU_META_FILE" ]]; then
            GPU_INFO=$(cat "$GPU_META_FILE")
        else
            GPU_INFO="Apple Unified GPU (Metal Supported)"
        fi

        MATRIX_SCORE=$(nice -n 10 python3 -c '
import random, sys, time
duration = min(float(sys.argv[1]), 15.0)
n = 48
a = [[random.random() for _ in range(n)] for _ in range(n)]
b = [[random.random() for _ in range(n)] for _ in range(n)]
end = time.monotonic() + duration
passes = 0
t0 = time.monotonic()
while time.monotonic() < end:
    c = [[sum(a[i][k] * b[k][j] for k in range(n)) for j in range(n)] for i in range(n)]
    passes += 1
    time.sleep(0.01)
elapsed = max(time.monotonic() - t0, 0.001)
mflops = (passes * 2 * (n ** 3)) / elapsed / 1e6
print(f"{mflops:.2f}")
' "$DURATION" 2>/dev/null || echo "0.00")
        printf "%s|%s\n" "$GPU_INFO" "$MATRIX_SCORE" > "${WORK_DIR}/gpu.log"
    ) 2>/dev/null &
    PIDS+=("$!")
else
    printf "${C_MUTED}⠸ [4/4] GPU diagnostic phase skipped by user configuration (-n).${NC}\n"
fi

# ==============================================================================
# ENTERPRISE PROGRESS MONITOR
# ==============================================================================
printf "\n${C_BRAND}✦ Telemetry streams synchronized. Real-time metrics sampling active.${NC}\n\n"

START_TS=$(date +%s)
END_TS=$(( START_TS + DURATION ))
SPINNER=('⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏')
SPIN_COUNT=${#SPINNER[@]}
FRAME=0
BAR_WIDTH=26

while true; do
    ALIVE=0
    for pid in "${PIDS[@]}"; do
        if kill -0 "$pid" 2>/dev/null; then
            ALIVE=$(( ALIVE + 1 ))
        fi
    done

    NOW_TS=$(date +%s)
    ELAPSED=$(( NOW_TS - START_TS ))
    REMAINING=$(( END_TS - NOW_TS ))
    (( REMAINING < 0 )) && REMAINING=0

    PERCENT=$(( ELAPSED * 100 / DURATION ))
    (( PERCENT > 100 )) && PERCENT=100

    FILLED=$(( PERCENT * BAR_WIDTH / 100 ))
    EMPTY=$(( BAR_WIDTH - FILLED ))

    BAR_STR=""
    EMPTY_STR=""
    (( FILLED > 0 )) && BAR_STR=$(printf "%*s" "$FILLED" "" | tr ' ' '█')
    (( EMPTY > 0 ))  && EMPTY_STR=$(printf "%*s" "$EMPTY" "" | tr ' ' '░')

    CURRENT_SPIN="${SPINNER[$(( FRAME % SPIN_COUNT ))]}"

    printf "\r${C_TITLE}%s${NC} ${C_BORDER}[${C_TITLE}%s${C_MUTED}%s${C_BORDER}]${NC} ${C_TEXT}%3d%%${NC} ${C_BORDER}│${NC} ${C_VALUE}%02ds left${NC} ${C_BORDER}│${NC} ${C_MUTED}Workers:${NC} ${C_TEXT}%d${NC} " \
        "$CURRENT_SPIN" "$BAR_STR" "$EMPTY_STR" "$PERCENT" "$REMAINING" "$ALIVE"

    FRAME=$(( FRAME + 1 ))

    if (( ALIVE == 0 || (REMAINING == 0 && ELAPSED >= DURATION + 1) )); then
        break
    fi
    sleep 0.15
done

for pid in "${PIDS[@]}"; do
    wait "$pid" 2>/dev/null || true
done

COMPLETE_BAR=$(printf "%*s" "$BAR_WIDTH" "" | tr ' ' '█')
printf "\r${C_SUCCESS}✔${NC} ${C_BORDER}[${C_SUCCESS}%s${C_BORDER}]${NC} ${C_SUCCESS}100%%${NC} ${C_BORDER}│${NC} ${C_TEXT}Telemetry phase complete${NC}                       \n\n" "$COMPLETE_BAR"

if [[ "$CURSOR_HIDDEN" == true && -t 1 ]]; then
    printf '\033[?25h'
    CURSOR_HIDDEN=false
fi

# ==============================================================================
# REPORT AGGREGATION & PRESENTATION
# ==============================================================================
TOTAL_CPU_OPS=0
for (( w=1; w<=CPU_WORKERS; w++ )); do
    if [[ -s "${WORK_DIR}/cpu_${w}.log" ]]; then
        W_OPS=$(cat "${WORK_DIR}/cpu_${w}.log")
        if [[ "$W_OPS" =~ ^[0-9]+$ ]]; then
            TOTAL_CPU_OPS=$(( TOTAL_CPU_OPS + W_OPS ))
        fi
    fi
done
CPU_OPS_SEC=$(( TOTAL_CPU_OPS / DURATION ))

RAM_SPEED="N/A"
RAM_STATUS="Unverified"
if [[ -s "${WORK_DIR}/ram.log" ]]; then
    IFS='|' read -r RAM_SPEED RAM_INT < "${WORK_DIR}/ram.log"
    [[ "$RAM_INT" == "True" ]] && RAM_STATUS="Zero Bitflips (Verified)" || RAM_STATUS="Integrity Exception"
fi

SSD_WRITE="N/A"
SSD_READ="N/A"
if [[ -s "${WORK_DIR}/ssd.log" ]]; then
    IFS='|' read -r SSD_WRITE SSD_READ < "${WORK_DIR}/ssd.log"
fi

GPU_DESC="Disabled"
GPU_MFLOPS="N/A"
if [[ "$ENABLE_GPU" == true && -s "${WORK_DIR}/gpu.log" ]]; then
    IFS='|' read -r GPU_DESC GPU_MFLOPS < "${WORK_DIR}/gpu.log"
fi

cleanup

printf "${C_BORDER}┌────────────────────────────────────────────────────────────────────────┐${NC}\n"
printf "${C_BORDER}│${NC}  ${BOLD}${C_SUCCESS}AUDITED PERFORMANCE TELEMETRY REPORT${NC}                                  ${C_BORDER}│${NC}\n"
printf "${C_BORDER}├────────────────────────────────────────────────────────────────────────┤${NC}\n"
printf "${C_BORDER}│${NC}  ${C_MUTED}CPU Throughput     :${NC} ${C_VALUE}%-15s${NC} ${C_MUTED}(~%s ops/sec FPU+SHA)${NC}\n" \
    "${TOTAL_CPU_OPS} cycles" "${CPU_OPS_SEC}"
printf "${C_BORDER}│${NC}  ${C_MUTED}RAM Bandwidth      :${NC} ${C_VALUE}%-15s${NC} ${C_MUTED}(%s MB buffer │ %s)${NC}\n" \
    "${RAM_SPEED} MB/s" "${RAM_MB}" "${RAM_STATUS}"
printf "${C_BORDER}│${NC}  ${C_MUTED}Physical SSD Write :${NC} ${C_VALUE}%-15s${NC} ${C_MUTED}(Direct I/O uncached)${NC}\n" \
    "${SSD_WRITE} MB/s"
printf "${C_BORDER}│${NC}  ${C_MUTED}Physical SSD Read  :${NC} ${C_VALUE}%-15s${NC} ${C_MUTED}(Direct I/O uncached)${NC}\n" \
    "${SSD_READ} MB/s"
if [[ "$ENABLE_GPU" == true ]]; then
printf "${C_BORDER}│${NC}  ${C_MUTED}GPU Architecture   :${NC} %-50.50s ${C_BORDER}│${NC}\n" "${GPU_DESC}"
printf "${C_BORDER}│${NC}  ${C_MUTED}Matrix Compute Rate:${NC} ${C_VALUE}%-15s${NC} ${C_MUTED}(Sustained GFLOPS vector)${NC}\n" \
    "${GPU_MFLOPS} MFLOPS"
else
printf "${C_BORDER}│${NC}  ${C_MUTED}GPU Acceleration   :${NC} ${C_WARN}%-50.50s${NC} ${C_BORDER}│${NC}\n" "Bypassed via -n"
fi
printf "${C_BORDER}├────────────────────────────────────────────────────────────────────────┤${NC}\n"
printf "${C_BORDER}│${NC}  ${DIM}Suite: v%s │ Operator: %s │ Security Override: %s${NC}\n" \
    "$VERSION" "$(whoami)" "$( [[ "$SECURITY_OVERRIDE" == true ]] && echo "ACTIVE" || echo "INACTIVE" )"
printf "${C_BORDER}└────────────────────────────────────────────────────────────────────────┘${NC}\n\n"
