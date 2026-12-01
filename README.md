<div align="center">

```
     ██╗██████╗  ██████╗  ██████╗ ████████╗██████╗ ██████╗ ██╗   ██╗
     ██║██╔══██╗██╔═████╗██╔═████╗╚══██╔══╝██╔══██╗╚════██╗██║   ██║
     ██║██████╔╝██║██╔██║██║██╔██║   ██║   ██║  ██║ █████╔╝██║   ██║
██   ██║██╔══██╗████╔╝██║████╔╝██║   ██║   ██║  ██║ ╚═══██╗╚██╗ ██╔╝
╚█████╔╝██║  ██║╚██████╔╝╚██████╔╝   ██║   ██████╔╝██████╔╝ ╚████╔╝ 
 ╚════╝ ╚═╝  ╚═╝ ╚═════╝  ╚═════╝    ╚═╝   ╚═════╝ ╚═════╝   ╚═══╝  
```

# Mac Performance Suite (Enterprise Edition)
**Zero-dependency hardware telemetry, memory integrity, and low-wear performance diagnostics for macOS.**

[![Platform](https://img.shields.io/badge/Platform-macOS%20(Apple%20Silicon%20%7C%20Intel)-0078D7?logo=apple&logoColor=white)](https://apple.com)
[![Compatibility](https://img.shields.io/badge/Shell-Bash%203.2%2B-228B22?logo=gnu-bash&logoColor=white)](https://gnu.org/software/bash)
[![Engine](https://img.shields.io/badge/Python-3.x%20Builtin-3776AB?logo=python&logoColor=white)](https://python.org)
[![Metal Supported](https://img.shields.io/badge/Metal-Supported-blueviolet)](#metal-and-vector-compute)
[![License](https://img.shields.io/badge/License-Proprietary%20%2F%20Restricted-red.svg)](#license)

</div>

---

## ⚡ Overview

**JR00TD3V Mac Performance Suite** is an enterprise-grade hardware benchmarking and telemetry utility written specifically for macOS Darwin. Designed for engineers, system administrators, and enthusiasts, it provides verified performance metrics while guaranteeing zero hardware fatigue.

Unlike conventional stress utilities that push hardware beyond safe thermal envelopes, this suite uses controlled time slices, low process priorities (`nice +10`), direct cache-bypassed I/O, and real-time thermal throttling governors.

---

## ✨ Key Features

- **🍎 Dual Silicon Compatibility:** Seamlessly profiles both **Apple Silicon** (M1/M2/M3/M4 Series) and **Intel Core** Mac hardware.
- **🛡️ Hardware Safeguards & Thermal Protection:**
  - Active governor inspection via `pmset -g therm` and `sysctl machdep.xcpm`.
  - Enforces minimum free disk thresholds (512 MB) before any disk operation.
  - Automatically restricts root (`sudo`) usage to prevent system pollution.
- **🚀 True Direct-IO Storage Telemetry:**
  - Uses Darwin kernel `F_NOCACHE` (`fcntl 48`) to completely bypass macOS Unified Buffer Cache (RAM cache), delivering **real physical SSD bandwidth** rather than virtual memory throughput.
  - Single-cycle write/read with immediate block deletion ensures negligible SSD write wear.
- **🧠 Zero-Bitflip RAM Verification:**
  - Evaluates RAM bandwidth across isolated bytearrays and validates bit consistency to detect potential memory defects without crashing user applications.
- **⚙️ Pure Native Dependencies:**
  - Runs out of the box on standard macOS installations. Zero Homebrew packages, pip wheels, or compiler requirements. Compatible with default macOS Bash 3.2+.
- **🎨 Executive Terminal UI:**
  - Modern ANSI 256-color palette (Slate / Steel Blue / Mint).
  - High-precision Braille animation spinner with real-time progress indicators.

---

## 🖥️ Terminal Interface Preview

```text
┌────────────────────────────────────────────────────────────────────────┐
│  JR00TD3V ENTERPRISE PERFORMANCE SUITE  v3.1.0 (macOS Enterprise)      │
│  Proprietary Telemetry Engine by jr00td3v │ All Rights Reserved        │
├────────────────────────────────────────────────────────────────────────┤
│  SYSTEM SPECIFICATIONS & ACTIVE PROFILE                                │
│  Hardware Model    : MacBook Pro (Mac15,3)                             │
│  Processor Units   : Apple M3 Pro (11 Cores)                           │
│  System Memory     : 18 GB RAM Unified Architecture                    │
│  Thermal Governor  : Normal (Optimal)                                  │
│                                                                        │
│  DIAGNOSTIC TEST PARAMETERS                                            │
│  Workload Target   : 20 Seconds                                        │
│  Compute Workers   : 2 Threads (Nice +10 background priority)          │
│  RAM Buffer Vector : 128 MB Allocated Memory                           │
│  Storage IO Engine : 16 MB Direct-IO (F_NOCACHE bypass)                │
│  GPU Acceleration  : Enabled (Metal Architecture)                      │
│  Security Envelope : ENFORCED (Hardware & Thermal Protection)          │
└────────────────────────────────────────────────────────────────────────┘
```

---

## 🚀 Quick Start

### 1. Clone or Download

```bash
# Clone the repository
git clone https://github.com/your-username/mac-performance-suite.git
cd mac-performance-suite

# Make the script executable
chmod +x suite.sh
```

### 2. Run Diagnostics

```bash
# Run default 20-second verified test
./suite.sh

# Run directly using bash
bash suite.sh
```

---

## ⚙️ Command-Line Options

| Flag | Parameter | Description | Default |
|:---:|:---:|:---|:---:|
| `-t` | `<seconds>` | Diagnostic duration (**Safe:** 5–60s \| **Override:** up to 600s) | `20s` |
| `-r` | `<MB>` | RAM buffer allocation (**Safe:** 32–512 MB \| **Override:** up to 4096 MB) | `128 MB` |
| `-s` | `<MB>` | Storage payload (**Safe:** 4–64 MB \| **Override:** up to 1024 MB) | `16 MB` |
| `-w` | `<threads>` | Active CPU compute worker threads | `2` |
| `-O`, `-f` | *None* | **Security Override:** Unlocks high stress limits and thermal bypass | `Disabled` |
| `-n` | *None* | Bypass GPU diagnostics and Metal matrix compute | `Enabled` |
| `-y` | *None* | Non-interactive execution (skip confirmation prompt) | `Interactive` |
| `-l` | *None* | Display proprietary legal notice and license | — |
| `-h` | *None* | Print help and CLI reference | — |

---

## 💡 Practical Examples

#### Non-Interactive Execution (CI / Automated Scripts)
```bash
./suite.sh -y
```

#### Multi-Threaded Stress Test (All Cores)
```bash
./suite.sh -w $(sysctl -n hw.ncpu) -t 30
```

#### Extended Memory & High-Load Profiling (Security Override)
```bash
./suite.sh -O -r 1024 -s 256 -t 60
```

#### Headless / CPU-Only Benchmark (No GPU)
```bash
./suite.sh -n -t 15
```

---

## 🔬 Architectural Details

### 1. Direct-IO Cache Bypass (`F_NOCACHE`)
In macOS, disk write operations are typically cached heavily in RAM through the Unified Buffer Cache. Most basic benchmark scripts inadvertently measure RAM transfer speeds (yielding misleading values of 12–20 GB/s). 

This suite applies the macOS Darwin-specific `fcntl(fd, 48, 1)` flag (`F_NOCACHE`), forcing the storage controller to commit data directly to the NAND controller and measure authentic NVMe/SSD bandwidth.

### 2. Zero Leakage Sandbox
All operations are performed in an ephemeral sandbox directory created with `mktemp -d` and `umask 077` (permissions `0700`). Whether execution finishes cleanly, fails, or is interrupted via `SIGINT` (`Ctrl+C`), signal traps guarantee that:
- Background threads are sent `SIGTERM`.
- Buffer files are synchronized and deleted.
- Terminal cursor visibility is restored.
- The isolated temporary directory is completely purged.

---

## 📋 Requirements

- **Operating System:** macOS 10.14 (Mojave) or newer (macOS Sonoma / Sequoia fully supported).
- **Architecture:** `arm64` (Apple Silicon M1/M2/M3/M4) or `x86_64` (Intel).
- **Interpreter:** Bash 3.2 or later (default `/bin/bash` in macOS).
- **Core Binaries:** `python3`, `sysctl`, `system_profiler`, `df`, `awk`, `mktemp`.

---

## ⚖️ License & Intellectual Property

```text
Copyright (c) 2026 jr00td3v. All rights reserved.

This source code, its structural design, algorithms, and visual presentation
are the exclusive property of jr00td3v. Local personal and diagnostic usage 
is permitted. Unauthorized commercial exploitation, redistribution, or modification
is strictly governed under the internal software license.
```

Inspect the full legal text at runtime:
```bash
./suite.sh -l
```