#!/usr/bin/env bash
# ==============================================================================
#                    MAC PERFORMANCE DIAGNOSTICS SUITE
# ==============================================================================
# Purpose      : Bounded, sequential performance diagnostics for macOS.
# Platform     : macOS (Apple Silicon and Intel)
# Shell        : Bash 3.2+
# Dependencies : Python 3.6+ (standard library only); Swift compiler is optional
#                and is required only for the native Metal GPU test.
# ==============================================================================
# SAFETY AND MEASUREMENT NOTICE
# ==============================================================================
# This tool performs short, bounded workloads. It does not guarantee zero
# hardware wear, does not measure physical NAND access, and is not a substitute
# for Apple Diagnostics, a dedicated memory tester, or a calibrated benchmark.
# Thermal information is reported only when macOS exposes a throttle indicator;
# this script does not read physical temperatures or provide active protection.
# ==============================================================================

set -Eeuo pipefail
IFS=$'\n\t'
umask 077

readonly APP_NAME="Mac Performance Diagnostics Suite"
readonly VERSION="1.0.0"
readonly DEFAULT_DURATION=10
readonly DEFAULT_RAM_MB=64
readonly DEFAULT_STORAGE_MB=16
readonly MIN_FREE_RESERVE_MB=256
readonly MAX_DURATION=60
readonly MAX_RAM_MB=128
readonly MAX_STORAGE_MB=64
readonly MAX_WORKERS=8

DURATION="$DEFAULT_DURATION"
RAM_MB="$DEFAULT_RAM_MB"
STORAGE_MB="$DEFAULT_STORAGE_MB"
CPU_WORKERS=2
WORKERS_EXPLICIT=false
SKIP_GPU=false
AUTO_ACCEPT=false
WORK_DIR=""
TMP_BASE=""
FAILED=false

# ==============================================================================
# TERMINAL PRESENTATION
# ==============================================================================
if [[ -t 1 ]]; then
    C_TITLE=$'\033[38;5;75m'
    C_TEXT=$'\033[38;5;253m'
    C_MUTED=$'\033[38;5;245m'
    C_SUCCESS=$'\033[38;5;79m'
    C_WARN=$'\033[38;5;215m'
    C_DANGER=$'\033[38;5;203m'
    C_BORDER=$'\033[38;5;240m'
    BOLD=$'\033[1m'
    DIM=$'\033[2m'
    NC=$'\033[0m'
else
    C_TITLE="" C_TEXT="" C_MUTED="" C_SUCCESS="" C_WARN=""
    C_DANGER="" C_BORDER="" BOLD="" DIM="" NC=""
fi

# ==============================================================================
# CLI HELPERS AND VALIDATION
# ==============================================================================
usage() {
    cat <<EOF
${C_TITLE}${BOLD}${APP_NAME} v${VERSION}${NC}

Usage: $(basename "$0") [options]

Options:
  -t <seconds>  CPU benchmark duration (5-${MAX_DURATION}; default ${DEFAULT_DURATION})
  -r <MB>       Each RAM buffer size (16-${MAX_RAM_MB}; peak about 3x; default ${DEFAULT_RAM_MB})
  -s <MB>       Storage test payload (4-${MAX_STORAGE_MB}; default ${DEFAULT_STORAGE_MB})
  -w <threads>  CPU worker threads (1-${MAX_WORKERS}, capped by available CPUs; default 2)
  -n            Skip the native Metal GPU test
  -y            Skip the interactive confirmation prompt
  -h            Show this help

Examples:
  ./mac_performance_diagnostics.sh
  ./mac_performance_diagnostics.sh -t 15 -r 96 -s 32
  ./mac_performance_diagnostics.sh -n -w 4 -y

Safety limits cannot be bypassed. Tests run sequentially to avoid cross-test
contention. Results are local measurements, not standardized benchmark scores.
EOF
}

die() {
    printf '%s[ERROR] %s%s\n' "$C_DANGER" "$1" "$NC" >&2
    exit 1
}

normalize_integer() {
    local name="$1" value="$2" minimum="$3" maximum="$4"
    [[ "$value" =~ ^[0-9]{1,3}$ ]] || die "$name must be a whole number."
    # Force base-10 parsing so values such as 08 are not treated as octal.
    value=$((10#$value))
    (( value >= minimum && value <= maximum )) || \
        die "$name must be between ${minimum} and ${maximum}."
    printf '%s' "$value"
}

while getopts ":t:r:s:w:nyh" opt; do
    case "$opt" in
        t) DURATION="$OPTARG" ;;
        r) RAM_MB="$OPTARG" ;;
        s) STORAGE_MB="$OPTARG" ;;
        w) CPU_WORKERS="$OPTARG"; WORKERS_EXPLICIT=true ;;
        n) SKIP_GPU=true ;;
        y) AUTO_ACCEPT=true ;;
        h) usage; exit 0 ;;
        :) die "Option -${OPTARG} requires an argument." ;;
        \?) die "Unknown option: -${OPTARG}" ;;
    esac
done
shift $((OPTIND - 1))
(( $# == 0 )) || die "Unexpected positional argument: $1"

DURATION=$(normalize_integer "Duration (-t)" "$DURATION" 5 "$MAX_DURATION")
RAM_MB=$(normalize_integer "RAM buffer (-r)" "$RAM_MB" 16 "$MAX_RAM_MB")
STORAGE_MB=$(normalize_integer "Storage payload (-s)" "$STORAGE_MB" 4 "$MAX_STORAGE_MB")
CPU_WORKERS=$(normalize_integer "CPU workers (-w)" "$CPU_WORKERS" 1 "$MAX_WORKERS")

# ==============================================================================
# PLATFORM AND HARDWARE DISCOVERY
# ==============================================================================
[[ "$(uname -s)" == "Darwin" ]] || die "Unsupported operating system. This suite requires macOS."
(( EUID != 0 )) || die "Do not run this utility as root or through sudo."

for required_command in sysctl python3 mktemp nice pmset; do
    command -v "$required_command" >/dev/null 2>&1 || \
        die "Required command not found: ${required_command}"
done

CPU_COUNT=$(sysctl -n hw.ncpu 2>/dev/null || printf '1')
[[ "$CPU_COUNT" =~ ^[0-9]+$ ]] || CPU_COUNT=1
(( CPU_COUNT >= 1 )) || CPU_COUNT=1
WORKER_LIMIT="$CPU_COUNT"
(( WORKER_LIMIT <= MAX_WORKERS )) || WORKER_LIMIT="$MAX_WORKERS"
if (( CPU_WORKERS > WORKER_LIMIT )); then
    if [[ "$WORKERS_EXPLICIT" == true ]]; then
        die "Requested workers exceed the supported limit (${WORKER_LIMIT})."
    fi
    CPU_WORKERS="$WORKER_LIMIT"
fi

HARDWARE_MODEL=$(sysctl -n hw.model 2>/dev/null || printf 'Unknown Mac model')
CPU_MODEL=$(sysctl -n machdep.cpu.brand_string 2>/dev/null || true)
[[ -n "$CPU_MODEL" ]] || CPU_MODEL="Apple Silicon / model string unavailable"
TOTAL_RAM_BYTES=$(sysctl -n hw.memsize 2>/dev/null || printf '0')
[[ "$TOTAL_RAM_BYTES" =~ ^[0-9]+$ ]] || TOTAL_RAM_BYTES=0
if (( TOTAL_RAM_BYTES > 0 )); then
    TOTAL_RAM_GB=$(( TOTAL_RAM_BYTES / 1073741824 ))
    RAM_PEAK_BYTES=$(( RAM_MB * 3 * 1024 * 1024 ))
    RAM_BUDGET_BYTES=$(( TOTAL_RAM_BYTES / 10 ))
    (( RAM_PEAK_BYTES <= RAM_BUDGET_BYTES )) || \
        die "The selected RAM test could allocate about three times -r, exceeding 10% of detected physical memory. Reduce -r."
else
    TOTAL_RAM_GB="Unknown"
fi
MACOS_VERSION=$(sw_vers -productVersion 2>/dev/null || printf 'Unknown')

# ==============================================================================
# TEMPORARY WORKSPACE AND CLEANUP
# ==============================================================================
TMP_BASE="${TMPDIR:-/tmp}"
TMP_BASE="${TMP_BASE%/}"
[[ -n "$TMP_BASE" ]] || TMP_BASE="/tmp"
[[ "$TMP_BASE" == /* ]] || die "TMPDIR must be an absolute path."
[[ -d "$TMP_BASE" && -w "$TMP_BASE" ]] || die "Temporary directory is not writable: ${TMP_BASE}"

WORK_DIR=$(mktemp -d "${TMP_BASE}/macperf.XXXXXXXX") || die "Unable to create a private temporary directory."

cleanup() {
    local exit_status=$?
    trap - EXIT INT TERM HUP
    if [[ -n "$WORK_DIR" && -d "$WORK_DIR" ]]; then
        rm -rf "$WORK_DIR" || true
    fi
    exit "$exit_status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

# ==============================================================================
# THERMAL THROTTLING INDICATOR
# ==============================================================================
# pmset exposes a scheduler/CPU speed limit on some macOS versions. This is a
# throttle indicator, not a physical temperature measurement.
read_thermal_limit() {
    pmset -g therm 2>/dev/null | awk -F= '
        /CPU_Speed_Limit/ {
            value = $2
            gsub(/[[:space:]]/, "", value)
            if (value ~ /^[0-9]+$/) print value
            exit
        }
    '
}

THERMAL_LIMIT=$(read_thermal_limit || true)
if [[ "$THERMAL_LIMIT" =~ ^[0-9]+$ ]]; then
    THERMAL_STATUS="CPU speed limit reported as ${THERMAL_LIMIT}% (pmset)"
    (( THERMAL_LIMIT >= 100 )) || \
        die "macOS reports active CPU throttling (${THERMAL_LIMIT}%). Let the system return to normal before benchmarking."
else
    THERMAL_STATUS="Not exposed by this macOS configuration"
fi

# ==============================================================================
# STORAGE CAPACITY PREFLIGHT
# ==============================================================================
python3 - "$WORK_DIR" "$STORAGE_MB" "$MIN_FREE_RESERVE_MB" <<'PY'
import shutil
import sys

work_dir = sys.argv[1]
payload_mb = int(sys.argv[2])
reserve_mb = int(sys.argv[3])
free_bytes = shutil.disk_usage(work_dir).free
required_bytes = (payload_mb + reserve_mb) * 1024 * 1024
if free_bytes < required_bytes:
    print(
        f"Insufficient free space on the temporary volume: "
        f"{free_bytes // (1024 * 1024)} MB available; "
        f"at least {payload_mb + reserve_mb} MB required.",
        file=sys.stderr,
    )
    raise SystemExit(1)
PY

# ==============================================================================
# OPTIONAL NATIVE METAL BENCHMARK PREPARATION
# ==============================================================================
GPU_READY=false
GPU_SKIP_REASON="Skipped by configuration"

if [[ "$SKIP_GPU" == false ]]; then
    if command -v swiftc >/dev/null 2>&1; then
        cat > "${WORK_DIR}/metal_benchmark.swift" <<'SWIFT'
import Foundation
import Metal
import CoreGraphics

func fail(_ message: String) -> Never {
    fputs("METAL_ERROR|\(message)\n", stderr)
    exit(2)
}

guard let device = MTLCreateSystemDefaultDevice() else {
    fail("No default Metal device is available.")
}

let shader = """
#include <metal_stdlib>
using namespace metal;
kernel void fused_multiply_add(
    device const float *a [[buffer(0)]],
    device const float *b [[buffer(1)]],
    device float *c [[buffer(2)]],
    uint index [[thread_position_in_grid]]) {
    if (index < 262144) {
        c[index] = fma(a[index], b[index], c[index]);
    }
}
"""

do {
    let library = try device.makeLibrary(source: shader, options: nil)
    guard let function = library.makeFunction(name: "fused_multiply_add") else {
        fail("Metal shader function could not be created.")
    }
    let pipeline = try device.makeComputePipelineState(function: function)
    guard let queue = device.makeCommandQueue() else {
        fail("Metal command queue could not be created.")
    }

    let elementCount = 262_144
    let bufferLength = elementCount * MemoryLayout<Float>.size
    let usesUnifiedMemory: Bool
    if #available(macOS 10.15, *) {
        usesUnifiedMemory = device.hasUnifiedMemory
    } else {
        usesUnifiedMemory = false
    }
    let storageMode: MTLResourceOptions = usesUnifiedMemory ? .storageModeShared : .storageModeManaged
    guard let aBuffer = device.makeBuffer(length: bufferLength, options: storageMode),
          let bBuffer = device.makeBuffer(length: bufferLength, options: storageMode),
          let cBuffer = device.makeBuffer(length: bufferLength, options: storageMode) else {
        fail("Metal buffers could not be allocated.")
    }

    let a = aBuffer.contents().bindMemory(to: Float.self, capacity: elementCount)
    let b = bBuffer.contents().bindMemory(to: Float.self, capacity: elementCount)
    let c = cBuffer.contents().bindMemory(to: Float.self, capacity: elementCount)
    for index in 0..<elementCount {
        a[index] = 0.5
        b[index] = 0.25
        c[index] = 0.0
    }
    if !usesUnifiedMemory {
        let modifiedRange = 0..<bufferLength
        aBuffer.didModifyRange(modifiedRange)
        bBuffer.didModifyRange(modifiedRange)
        cBuffer.didModifyRange(modifiedRange)
    }

    let threadWidth = max(1, pipeline.threadExecutionWidth)
    let groupSize = MTLSize(width: threadWidth, height: 1, depth: 1)
    let groupCount = MTLSize(
        width: (elementCount + threadWidth - 1) / threadWidth,
        height: 1,
        depth: 1
    )

    let requestedSeconds = CommandLine.arguments.count > 1
        ? (Double(CommandLine.arguments[1]) ?? 3.0)
        : 3.0
    let duration = min(max(requestedSeconds, 1.0), 5.0)
    let start = ProcessInfo.processInfo.systemUptime
    var dispatches = 0

    while ProcessInfo.processInfo.systemUptime - start < duration {
        guard let commandBuffer = queue.makeCommandBuffer(),
              let encoder = commandBuffer.makeComputeCommandEncoder() else {
            fail("Metal command buffer or encoder could not be created.")
        }
        encoder.setComputePipelineState(pipeline)
        encoder.setBuffer(aBuffer, offset: 0, index: 0)
        encoder.setBuffer(bBuffer, offset: 0, index: 1)
        encoder.setBuffer(cBuffer, offset: 0, index: 2)
        for _ in 0..<16 {
            encoder.dispatchThreadgroups(groupCount, threadsPerThreadgroup: groupSize)
            dispatches += 1
        }
        encoder.endEncoding()
        if !usesUnifiedMemory {
            guard let blitEncoder = commandBuffer.makeBlitCommandEncoder() else {
                fail("Metal managed-resource synchronization encoder could not be created.")
            }
            blitEncoder.synchronize(resource: cBuffer)
            blitEncoder.endEncoding()
        }
        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()
        if commandBuffer.status == .error {
            fail(commandBuffer.error?.localizedDescription ?? "Metal command buffer failed.")
        }
    }

    let elapsed = max(ProcessInfo.processInfo.systemUptime - start, 0.000001)
    let expected = 0.125 * Float(dispatches)
    let actual = c[0]
    let tolerance = max(0.01, abs(expected) * 0.0001)
    guard abs(actual - expected) <= tolerance else {
        fail("GPU output validation failed.")
    }

    let operations = Double(elementCount) * 2.0 * Double(dispatches)
    let gflops = operations / elapsed / 1_000_000_000.0
    print("\(device.name)|\(dispatches)|\(elapsed)|\(gflops)")
} catch {
    fail(error.localizedDescription)
}
SWIFT
        if swiftc -O \
            -framework Metal \
            -framework Foundation \
            -framework CoreGraphics \
            "${WORK_DIR}/metal_benchmark.swift" \
            -o "${WORK_DIR}/metal_benchmark" \
            >"${WORK_DIR}/metal_compile.log" 2>&1; then
            GPU_READY=true
            GPU_SKIP_REASON=""
        else
            GPU_SKIP_REASON="Swift/Metal helper compilation failed"
            printf '%s[WARN] Native Metal helper could not be compiled:%s\n' "$C_WARN" "$NC" >&2
            cat "${WORK_DIR}/metal_compile.log" >&2 || true
        fi
    else
        GPU_SKIP_REASON="swiftc is unavailable (Xcode Command Line Tools or Xcode required)"
    fi
fi

# ==============================================================================
# OPERATOR CONFIRMATION
# ==============================================================================
printf '\n%s%s%s\n' "$C_TITLE" "$BOLD$APP_NAME v$VERSION" "$NC"
printf '%sHardware model :%s %s\n' "$C_MUTED" "$NC" "$HARDWARE_MODEL"
printf '%sCPU            :%s %s (%s logical CPUs)\n' "$C_MUTED" "$NC" "$CPU_MODEL" "$CPU_COUNT"
printf '%sMemory         :%s %s GB reported\n' "$C_MUTED" "$NC" "$TOTAL_RAM_GB"
printf '%smacOS          :%s %s\n' "$C_MUTED" "$NC" "$MACOS_VERSION"
printf '%sThermal status :%s %s\n' "$C_MUTED" "$NC" "$THERMAL_STATUS"
printf '%sCPU workers    :%s %s\n' "$C_MUTED" "$NC" "$CPU_WORKERS"
printf '%sProfile        :%s Sequential, bounded workloads\n' "$C_MUTED" "$NC"
printf '%sCPU / RAM / SSD:%s %ss / %s MB per RAM buffer / %s MB\n' "$C_MUTED" "$NC" "$DURATION" "$RAM_MB" "$STORAGE_MB"
if [[ "$SKIP_GPU" == true ]]; then
    printf '%sGPU            :%s Disabled by -n\n' "$C_MUTED" "$NC"
elif [[ "$GPU_READY" == true ]]; then
    printf '%sGPU            :%s Native Metal test ready\n' "$C_MUTED" "$NC"
else
    printf '%sGPU            :%s Not available (%s)\n' "$C_MUTED" "$NC" "$GPU_SKIP_REASON"
fi
printf '\n%sNo thermal or hardware-wear guarantee is made. Do not run during critical work.%s\n' "$C_WARN" "$NC"

if [[ "$AUTO_ACCEPT" == false && -t 0 ]]; then
    printf '%sPress Enter to begin, or Ctrl+C to cancel...%s ' "$C_TEXT" "$NC"
    read -r _
fi

# ==============================================================================
# BENCHMARK 1: CPU SHA-256 THROUGHPUT
# ==============================================================================
CPU_STATUS="NOT RUN"
CPU_HASHES="N/A"
CPU_HASH_RATE="N/A"
CPU_THROUGHPUT="N/A"
CPU_ELAPSED="N/A"

printf '\n%s[1/4] CPU SHA-256 throughput...%s\n' "$C_TITLE" "$NC"
if CPU_RESULT=$(nice -n 10 python3 - "$DURATION" "$CPU_WORKERS" 2>"${WORK_DIR}/cpu.err" <<'PY'
import concurrent.futures
import hashlib
import sys
import threading
import time

duration = float(sys.argv[1])
workers = int(sys.argv[2])
payload = b"mac-performance-diagnostics-cpu-payload" * 2048
stop = threading.Event()

def worker():
    count = 0
    while not stop.is_set():
        hashlib.sha256(payload).digest()
        count += 1
    return count

start = time.perf_counter()
with concurrent.futures.ThreadPoolExecutor(max_workers=workers) as executor:
    futures = [executor.submit(worker) for _ in range(workers)]
    deadline = start + duration
    while time.perf_counter() < deadline:
        time.sleep(0.01)
    stop.set()
    hashes = sum(future.result() for future in futures)
elapsed = max(time.perf_counter() - start, 0.000001)
hash_rate = hashes / elapsed
mib_per_second = (hashes * len(payload)) / elapsed / (1024 * 1024)
print(f"{hashes}|{elapsed:.3f}|{hash_rate:.2f}|{mib_per_second:.2f}")
PY
); then
    IFS='|' read -r CPU_HASHES CPU_ELAPSED CPU_HASH_RATE CPU_THROUGHPUT <<< "$CPU_RESULT"
    CPU_STATUS="PASS"
else
    CPU_STATUS="FAILED"
    FAILED=true
    printf '%sCPU test failed. Details: %s%s\n' "$C_DANGER" "${WORK_DIR}/cpu.err" "$NC"
    cat "${WORK_DIR}/cpu.err" >&2 || true
fi

# ==============================================================================
# BENCHMARK 2: RAM PATTERN CHECK AND COPY THROUGHPUT
# ==============================================================================
RAM_STATUS="NOT RUN"
RAM_THROUGHPUT="N/A"
RAM_PASSES="N/A"

printf '%s[2/4] RAM pattern verification and copy throughput...%s\n' "$C_TITLE" "$NC"
if RAM_RESULT=$(nice -n 10 python3 - "$RAM_MB" 2>"${WORK_DIR}/ram.err" <<'PY'
import sys
import time

size_bytes = int(sys.argv[1]) * 1024 * 1024
source = bytearray(size_bytes)
destination = bytearray(size_bytes)
patterns = (0x00, 0xFF, 0xAA, 0x55, 0x33, 0xCC)

# Verify every byte for several complementary data patterns.
for pattern in patterns:
    expected = bytes((pattern,)) * size_bytes
    source[:] = expected
    if source != expected:
        raise SystemExit(f"Source pattern verification failed: 0x{pattern:02X}")
    destination[:] = source
    if destination != expected:
        raise SystemExit(f"Copy verification failed: 0x{pattern:02X}")

# Measure repeated full-buffer copies after the integrity pass.
passes = 8
start = time.perf_counter()
for _ in range(passes):
    destination[:] = source
elapsed = max(time.perf_counter() - start, 0.000001)
if destination != source:
    raise SystemExit("Final full-buffer comparison failed.")

# Count both source reads and destination writes as effective copy traffic.
traffic_bytes = passes * size_bytes * 2
mib_per_second = traffic_bytes / elapsed / (1024 * 1024)
print(f"{mib_per_second:.2f}|{passes}")
PY
); then
    IFS='|' read -r RAM_THROUGHPUT RAM_PASSES <<< "$RAM_RESULT"
    RAM_STATUS="PASS"
else
    RAM_STATUS="FAILED"
    FAILED=true
    printf '%sRAM test failed. Details follow:%s\n' "$C_DANGER" "$NC"
    cat "${WORK_DIR}/ram.err" >&2 || true
fi

# ==============================================================================
# BENCHMARK 3: UNCACHED FILE I/O REQUEST (DARWIN F_NOCACHE)
# ==============================================================================
SSD_STATUS="NOT RUN"
SSD_WRITE_RATE="N/A"
SSD_READ_RATE="N/A"
SSD_VERIFICATION="NOT VERIFIED"

printf '%s[3/4] Storage file I/O (F_NOCACHE requested)...%s\n' "$C_TITLE" "$NC"
if SSD_RESULT=$(nice -n 10 python3 - "$STORAGE_MB" "$WORK_DIR" 2>"${WORK_DIR}/storage.err" <<'PY'
import fcntl
import hashlib
import os
import sys
import time

size_bytes = int(sys.argv[1]) * 1024 * 1024
work_dir = sys.argv[2]
path = os.path.join(work_dir, "storage-test.bin")
payload = os.urandom(size_bytes)
expected_digest = hashlib.sha256(payload).digest()
fd = None

try:
    fd = os.open(path, os.O_CREAT | os.O_EXCL | os.O_RDWR, 0o600)
    # F_NOCACHE is Darwin-specific. Fail closed if the request is unsupported.
    fcntl.fcntl(fd, 48, 1)
    with os.fdopen(fd, "w+b", buffering=0) as stream:
        fd = None
        view = memoryview(payload)
        written = 0
        write_start = time.perf_counter()
        while written < size_bytes:
            count = stream.write(view[written:])
            if not count:
                raise OSError("Short write while writing the storage payload.")
            written += count
        stream.flush()
        os.fsync(stream.fileno())
        write_elapsed = max(time.perf_counter() - write_start, 0.000001)

        readback = bytearray(size_bytes)
        read_view = memoryview(readback)
        stream.seek(0)
        received = 0
        read_start = time.perf_counter()
        while received < size_bytes:
            count = stream.readinto(read_view[received:])
            if not count:
                raise OSError("Unexpected end of file during the storage read test.")
            received += count
        read_elapsed = max(time.perf_counter() - read_start, 0.000001)

    actual_digest = hashlib.sha256(readback).digest()
    if actual_digest != expected_digest:
        raise SystemExit("Storage read-back integrity check failed.")

    write_mib_s = (size_bytes / (1024 * 1024)) / write_elapsed
    read_mib_s = (size_bytes / (1024 * 1024)) / read_elapsed
    print(f"{write_mib_s:.2f}|{read_mib_s:.2f}|PASS")
finally:
    if fd is not None:
        os.close(fd)
    try:
        os.unlink(path)
    except FileNotFoundError:
        pass
PY
); then
    IFS='|' read -r SSD_WRITE_RATE SSD_READ_RATE SSD_VERIFICATION <<< "$SSD_RESULT"
    SSD_STATUS="PASS"
else
    SSD_STATUS="FAILED"
    FAILED=true
    printf '%sStorage test failed. Details follow:%s\n' "$C_DANGER" "$NC"
    cat "${WORK_DIR}/storage.err" >&2 || true
fi

# ==============================================================================
# BENCHMARK 4: NATIVE METAL COMPUTE
# ==============================================================================
GPU_STATUS="SKIPPED"
GPU_DEVICE="N/A"
GPU_GFLOPS="N/A"
GPU_DISPATCHES="N/A"

printf '%s[4/4] Native Metal compute...%s\n' "$C_TITLE" "$NC"
if [[ "$SKIP_GPU" == true ]]; then
    GPU_SKIP_REASON="Skipped by configuration"
elif [[ "$GPU_READY" == true ]]; then
    GPU_DURATION="$DURATION"
    (( GPU_DURATION > 5 )) && GPU_DURATION=5
    if GPU_RESULT=$("${WORK_DIR}/metal_benchmark" "$GPU_DURATION" 2>"${WORK_DIR}/metal.err"); then
        IFS='|' read -r GPU_DEVICE GPU_DISPATCHES GPU_ELAPSED GPU_GFLOPS <<< "$GPU_RESULT"
        GPU_STATUS="PASS"
    else
        GPU_STATUS="FAILED"
        GPU_SKIP_REASON="Metal execution or output verification failed"
        FAILED=true
        cat "${WORK_DIR}/metal.err" >&2 || true
    fi
else
    GPU_SKIP_REASON="${GPU_SKIP_REASON}"
fi

# ==============================================================================
# FINAL REPORT
# ==============================================================================
printf '\n%s%sDIAGNOSTIC REPORT%s\n' "$C_BORDER" "$BOLD" "$NC"
printf '%sCPU SHA-256 throughput :%s %s hashes/s | %s MiB/s | %s (%s s)\n' \
    "$C_MUTED" "$NC" "$CPU_HASH_RATE" "$CPU_THROUGHPUT" "$CPU_STATUS" "$CPU_ELAPSED"
printf '%sRAM pattern check      :%s %s | %s MB per buffer | %s MiB/s effective copy traffic | %s passes\n' \
    "$C_MUTED" "$NC" "$RAM_STATUS" "$RAM_MB" "$RAM_THROUGHPUT" "$RAM_PASSES"
printf '%sStorage write          :%s %s MiB/s (%s)\n' \
    "$C_MUTED" "$NC" "$SSD_WRITE_RATE" "$SSD_STATUS"
printf '%sStorage read           :%s %s MiB/s | read-back: %s\n' \
    "$C_MUTED" "$NC" "$SSD_READ_RATE" "$SSD_VERIFICATION"
printf '%sMetal GPU              :%s %s\n' "$C_MUTED" "$NC" "$GPU_STATUS"
if [[ "$GPU_STATUS" == "PASS" ]]; then
    printf '%sGPU device              :%s %s\n' "$C_MUTED" "$NC" "$GPU_DEVICE"
    printf '%sGPU compute             :%s %s GFLOP/s effective | %s dispatches\n' \
        "$C_MUTED" "$NC" "$GPU_GFLOPS" "$GPU_DISPATCHES"
elif [[ "$GPU_STATUS" != "PASS" ]]; then
    printf '%sGPU note                :%s %s\n' "$C_MUTED" "$NC" "$GPU_SKIP_REASON"
fi
printf '%sThermal indicator       :%s %s\n' "$C_MUTED" "$NC" "$THERMAL_STATUS"
printf '%sStorage cache policy    :%s F_NOCACHE requested; this is not physical NAND measurement\n' "$C_MUTED" "$NC"
printf '%sTest mode               :%s Sequential; bounded; temporary files removed on exit\n' "$C_MUTED" "$NC"

if [[ "$FAILED" == true ]]; then
    printf '\n%sOne or more tests failed. Do not interpret missing metrics as zero performance.%s\n' "$C_DANGER" "$NC"
    exit 1
fi

printf '\n%sAll available tests completed. Results are local diagnostics, not standardized scores.%s\n' "$C_SUCCESS" "$NC"
exit 0
