# Phase 2 Specification: Swift Native Core

## Overview

Phase 2 transforms the Python prototype into a production-ready Swift application with native performance, low battery impact, and a polished menu bar UI.

## Goals

1. **Performance**: Native `libproc` calls instead of Python's `psutil`
2. **Efficiency**: Smart thresholds to avoid alert fatigue
3. **UI**: SwiftUI menu bar app with real-time stats
4. **AI**: Local LLM integration (Ollama first, MLX later)

---

## Component Specifications

### 1. ProcessMonitor Module

**Purpose**: Fetch real-time CPU and memory usage for all processes.

**API**:
```swift
struct ProcessInfo: Identifiable, Sendable {
    let pid: pid_t
    let name: String
    let cpuUsage: Double      // Percentage (0-100+)
    let memoryUsage: UInt64   // Bytes
    let memoryPercent: Double // Percentage of total RAM
}

protocol ProcessMonitoring: Sendable {
    func getAllProcesses() async throws -> [ProcessInfo]
    func getSystemCPU() async throws -> Double
    func getSystemMemory() async throws -> (used: UInt64, total: UInt64, percent: Double)
}

final class ProcessMonitor: ProcessMonitoring { ... }
```

**Implementation Details**:
- Use `libproc.h` via bridging header
- `proc_listallpids()` to enumerate PIDs
- `proc_pidinfo()` with `PROC_PIDTASKINFO` for CPU/memory per process
- `host_processor_info()` for system-wide CPU
- `host_statistics64()` for memory pressure

**Sampling Strategy**:
- Poll every 3 seconds (configurable)
- CPU % requires delta calculation between samples

---

### 2. AnomalyDetector Module

**Purpose**: Determine if current system state is "abnormal" without triggering on every spike.

**API**:
```swift
struct AnomalyReport {
    let isAnomaly: Bool
    let severity: Severity       // .low, .medium, .high, .critical
    let topOffenders: [ProcessInfo]
    let systemCPU: Double
    let systemMemory: Double
    let reason: String           // "CPU spike sustained for 15s"
}

enum Severity: Int, Comparable {
    case low = 1, medium = 2, high = 3, critical = 4
}

protocol AnomalyDetecting: Sendable {
    func analyze(current: SystemSnapshot, history: [SystemSnapshot]) -> AnomalyReport
}

final class AnomalyDetector: AnomalyDetecting { ... }
```

**Detection Logic**:

1. **Static Thresholds** (immediate alerts):
   - CPU > 95% for > 30 seconds → `.critical`
   - Memory > 90% → `.high`

2. **Dynamic Thresholds** (MAD-based):
   - Calculate Median Absolute Deviation over last 5 minutes
   - Alert if current value > median + (3 * MAD)

3. **Debouncing**:
   - Spike must persist for N seconds before alerting
   - Configurable per-severity: critical=5s, high=15s, medium=30s

4. **Cooldown**:
   - After an alert, suppress same alert for 60 seconds

---

### 3. LLMAnalyzer Module

**Purpose**: Generate human-readable explanations and recommendations.

**API**:
```swift
struct AnalysisResult {
    let explanation: String      // "Chrome is using high CPU, likely due to a tab"
    let recommendation: Action   // .kill, .throttle, .ignore
    let confidence: Double       // 0.0 - 1.0
    let targetPID: pid_t?
}

enum Action {
    case kill(pid: pid_t)
    case throttle(pid: pid_t)
    case ignore
    case askUser(message: String)
}

protocol LLMAnalyzing: Sendable {
    func analyze(anomaly: AnomalyReport) async throws -> AnalysisResult
}

// Phase 2a: Ollama-based (HTTP API)
final class OllamaAnalyzer: LLMAnalyzing { ... }

// Phase 2b: MLX-based (in-process, future)
// final class MLXAnalyzer: LLMAnalyzing { ... }
```

**Prompt Template**:
```
System: You are a macOS performance analyst. Analyze this system state and recommend an action.

Current State:
- System CPU: {cpu}%
- System Memory: {mem}%
- Top Processes:
{process_list}

The system has been in this state for {duration} seconds.

Respond in JSON:
{
  "explanation": "Brief explanation of the likely cause",
  "recommendation": "kill|throttle|ignore",
  "target_process": "process name or null",
  "confidence": 0.0-1.0
}
```

---

### 4. MenuBarUI Module

**Purpose**: SwiftUI-based menu bar app showing status and alerts.

**Components**:

```swift
@main
struct MacMindApp: App {
    @StateObject var viewModel = MacMindViewModel()
    
    var body: some Scene {
        MenuBarExtra {
            ContentView(viewModel: viewModel)
        } label: {
            StatusLabel(cpu: viewModel.systemCPU, mem: viewModel.systemMemory)
        }
        .menuBarExtraStyle(.window)
    }
}
```

**UI States**:

1. **Normal**: `[C:23 M:45]` - Green tint
2. **Warning**: `[C:78 M:82]` - Yellow tint  
3. **Alert**: `[! CPU]` - Red, pulsing

**Popover Contents**:
- Current CPU/Memory gauges
- Top 5 processes list
- Alert card (when anomaly detected) with:
  - LLM explanation
  - Action buttons: [Kill Process] [Throttle] [Ignore]
- Settings gear icon

---

### 5. ActionExecutor Module

**Purpose**: Execute remediation actions safely.

**API**:
```swift
protocol ActionExecuting: Sendable {
    func killProcess(pid: pid_t) async throws
    func throttleProcess(pid: pid_t, cpuLimit: Int) async throws
    func unthrottleProcess(pid: pid_t) async throws
}

final class ActionExecutor: ActionExecuting { ... }
```

**Implementation**:
- `kill(pid, SIGTERM)` for graceful termination
- `kill(pid, SIGKILL)` if SIGTERM fails after 3 seconds
- Future: `task_policy` API for CPU throttling (requires entitlements)

**Safety**:
- Never kill system processes (PID < 100 or owned by root)
- Whitelist of protected processes: `kernel_task`, `launchd`, `WindowServer`

---

## Data Flow

```
┌─────────────────┐
│ ProcessMonitor  │ ─── every 3s ───┐
└─────────────────┘                 │
                                    ▼
                           ┌─────────────────┐
                           │ SystemSnapshot  │
                           │ (CPU, Mem, PIDs)│
                           └────────┬────────┘
                                    │
                                    ▼
                           ┌─────────────────┐
                           │ AnomalyDetector │
                           └────────┬────────┘
                                    │
                          ┌─────────┴─────────┐
                          │                   │
                     No Anomaly           Anomaly
                          │                   │
                          ▼                   ▼
                    Update UI only    ┌─────────────────┐
                                      │  LLMAnalyzer    │
                                      └────────┬────────┘
                                               │
                                               ▼
                                      ┌─────────────────┐
                                      │ Show Alert UI   │
                                      │ + Action Buttons│
                                      └────────┬────────┘
                                               │
                                          User Click
                                               │
                                               ▼
                                      ┌─────────────────┐
                                      │ ActionExecutor  │
                                      └─────────────────┘
```

---

## File Structure

```
mac-mind/
├── Package.swift
├── Sources/
│   └── MacMind/
│       ├── App/
│       │   ├── MacMindApp.swift
│       │   └── MacMindViewModel.swift
│       ├── Monitor/
│       │   ├── ProcessMonitor.swift
│       │   ├── ProcessInfo.swift
│       │   └── SystemSnapshot.swift
│       ├── Detector/
│       │   ├── AnomalyDetector.swift
│       │   ├── AnomalyReport.swift
│       │   └── MADCalculator.swift
│       ├── Analyzer/
│       │   ├── LLMAnalyzer.swift
│       │   ├── OllamaClient.swift
│       │   └── AnalysisResult.swift
│       ├── Actions/
│       │   └── ActionExecutor.swift
│       └── UI/
│           ├── ContentView.swift
│           ├── StatusLabel.swift
│           ├── ProcessListView.swift
│           └── AlertCardView.swift
├── Tests/
│   └── MacMindTests/
│       ├── ProcessMonitorTests.swift
│       ├── AnomalyDetectorTests.swift
│       └── MADCalculatorTests.swift
└── docs/
```

---

## Testing Strategy

### Unit Tests
- `ProcessMonitorTests`: Mock `libproc` calls, verify parsing
- `AnomalyDetectorTests`: Feed synthetic data, verify detection logic
- `MADCalculatorTests`: Verify statistical calculations

### Integration Tests
- Monitor + Detector integration
- Ollama client integration (requires local Ollama)

### Manual Testing
- Run app, artificially spike CPU with `yes > /dev/null`
- Verify alert appears within expected timeframe

---

## Dependencies

```swift
// Package.swift
dependencies: [
    // None for Phase 2a - pure Swift + system frameworks
]
```

Future (Phase 2b):
- `swift-argument-parser` for CLI mode
- `GRDB.swift` for baseline storage
- MLX Swift bindings

---

## Milestones

| Milestone | Deliverable | Tests |
|-----------|-------------|-------|
| M1 | ProcessMonitor returns real data | Unit tests pass |
| M2 | AnomalyDetector flags spikes | Unit tests pass |
| M3 | Menu Bar UI shows live stats | Manual verification |
| M4 | Ollama integration works | Integration test |
| M5 | Full loop: spike → alert → kill | E2E manual test |
