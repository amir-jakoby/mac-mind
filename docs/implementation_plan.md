# Implementation Plan: MacMind (AI Activity Monitor)

## Architecture Overview

**Core Philosophy**: Privacy-first, local-only, "Silent Sentinel".
**Goal**: A menu bar app that detects resource spikes, explains them using local AI, and offers one-click remediation.

### High-Level Components

1.  **Monitor (Data Ingestion)**:
    *   **Endpoint Security Client (Swift)**: Subscribes to `ES_EVENT_TYPE_NOTIFY_EXEC`, `EXIT`.
    *   **Sampler (Swift/C)**: Polls `libproc` and `sysctl` for CPU/RAM usage of active PIDs.
    *   **Window Context (Swift)**: Uses Accessibility API to fetch active window titles for browser attribution.

2.  **Filter (The Gatekeeper)**:
    *   **Statistical Model**: Rolling average + Median Absolute Deviation (MAD) per application.
    *   **Logic**: If `Current_CPU > (Baseline + 2σ)` AND `Duration > 10s` -> Trigger Inference.

3.  **Analyzer (The Brain)**:
    *   **Engine**: MLX (Apple Silicon optimized).
    *   **Model**: Llama 3.2 1B (4-bit quantized).
    *   **Task**: Receives JSON of system state + recent logs. Outputs: `{ "cause": "string", "severity": "high", "recommendation": "kill_process" }`.

4.  **UI & Controller**:
    *   **Menu Bar App**: SwiftUI `MenuBarExtra`.
    *   **Notifications**: `UserNotifications` framework for actionable alerts.
    *   **Action Engine**: Executes `kill`, `task_policy` (throttle), or `renice`.

---

## Phased Rollout

### Phase 1: Python Prototype (The "Paper Tiger")
*Goal: Validate the "Detect -> Analyze -> Alert" loop.*
*   **Stack**: Python, `rumps` (UI), `psutil` (Monitoring), `Ollama` (Inference).
*   **Capabilities**:
    *   Poll every 5s.
    *   Detect CPU > 80%.
    *   Send process list to local Ollama instance.
    *   Show Alert with reasoning.
    *   Simple Kill button.
*   **Limitation**: High latency, battery drain, no browser context.

### Phase 2: Swift Native Core (The Foundation)
*Goal: Performance and battery efficiency.*
*   **Stack**: Swift, SwiftUI.
*   **Tasks**:
    *   Replace `psutil` with native `libproc` calls.
    *   Implement "Smart Thresholds" (ignore short spikes).
    *   Build the Menu Bar UI with SwiftUI.
    *   Integrate `MLXSwift` to run the model in-process (removing Ollama dependency).

### Phase 3: Advanced Context (The "Agent")
*Goal: Solving the "Why".*
*   **Tasks**:
    *   Implement Accessibility API reader for Window Titles.
    *   Integrate Endpoint Security framework for process lifecycle tracking.
    *   Build the per-app baseline database (SQLite).

---

## Tech Stack (Production)

| Component | Technology | Notes |
| :--- | :--- | :--- |
| **Language** | Swift (v5.9+) | Native performance, safety. |
| **UI** | SwiftUI | `MenuBarExtra` API. |
| **Inference** | MLX / MLXSwift | Optimized for Apple Silicon UMA. |
| **Model** | Llama 3.2 1B | Quantized to 4-bit (~700MB RAM). |
| **Monitoring** | Endpoint Security + libproc | `BSM` (Basic Security Module) as backup. |
| **Storage** | SQLite (via GRDB.swift) | Storing historical baselines. |
| **Distribution** | DMG (Notarized) | Likely outside Mac App Store due to permissions. |

## Directory Structure (Planned)

```
mac-mind/
├── docs/                 # Documentation
├── prototype/            # Phase 1 Python code
└── src/                  # Phase 2 Swift code
    ├── Monitor/          # ES Client & libproc wrappers
    ├── Analyzer/         # MLX integration
    ├── Data/             # SQLite & Baseline logic
    └── UI/               # SwiftUI views
```
