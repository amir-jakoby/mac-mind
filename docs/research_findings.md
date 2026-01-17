# Research Findings: Agentic AI Observability for macOS

## Executive Summary
The transition from passive system monitoring (Activity Monitor, iStat Menus) to active, agentic observability represents a significant shift in macOS utility software. "MacMind" aims to fill this gap by combining real-time telemetry with local AI inference to not just report *what* is happening, but explain *why* and offer *remediation*.

## Key Insights

### 1. Data Acquisition Strategy
*   **Legacy Approach**: Polling `libproc` or `sysctl` (used by most current tools). Misses short-lived processes and is resource-intensive at high frequencies.
*   **Modern Approach**: **Endpoint Security (ES) Framework**.
    *   Event-driven stream (EXEC, EXIT, FORK, MMAP).
    *   Runs in user space (safer than kexts).
    *   Allows construction of "behavioral graphs" rather than just snapshots.
*   **Metrics**: Combine ES events with `MetricKit` (long-term energy/performance trends) and `libproc` (instantaneous CPU/RAM values).

### 2. The Browser "Blindspot"
*   **Problem**: Browsers (Chrome, Safari) run as parent processes with opaque "Helper" children. The OS sees "Google Chrome Helper" consuming 100% CPU, but not *which tab* causes it.
*   **Solution**: **Accessibility API (AX)**.
    *   Correlate process spikes with the frontmost window title.
    *   Example deduction: "Chrome Process 1234 (85% CPU) coincides with active window 'Figma - Project X'".

### 3. Architecture & Filtering
*   **Alert Fatigue Risk**: Raw LLM analysis on every event is too slow and battery-draining.
*   **Two-Stage Pipeline**:
    1.  **Heuristic/Statistical Filter**: Use lightweight algorithms (Isolation Forest, MAD) to discard 99% of "normal" noise.
    2.  **Semantic Inference**: Only pass anomalies to the Local LLM.
*   **Baseline Learning**: The system must learn per-app baselines (e.g., Xcode compiling = high CPU is normal; Notes app = high CPU is abnormal).

### 4. Local Inference (Apple Silicon)
*   **Hardware Advantage**: Unified Memory Architecture (UMA) allows zero-copy access between CPU/GPU.
*   **Framework**: **MLX** (Apple's array framework) is preferred over Ollama for production apps due to tighter integration and efficiency.
*   **Model Sizing**:
    *   **Llama 3.2 1B (Quantized)**: Capable of >200 tokens/sec on M1 Max. Sufficient for classification and simple reasoning.
    *   **Llama 3.2 3B**: ~70 tokens/sec on M1. Better reasoning, higher cost.

### 5. Interaction Model
*   **From Dashboard to Copilot**: Users shouldn't stare at graphs. Interaction should be:
    *   **Silent Sentinel**: Background monitoring.
    *   **Contextual Alert**: "Chrome is slowing down your Zoom call."
    *   **Actionable**: "Throttle Chrome?" or "Kill Tab?"

## Market Gap
*   **Existing Tools**:
    *   *Visualization*: iStat Menus, Stats (Excellent data, zero insight).
    *   *Cleaning*: CleanMyMac (Rule-based, no learning).
    *   *Control*: App Tamer (Manual throttling rules).
*   **Opportunity**: A "Self-Healing" agent that uses local AI to autonomously manage performance privacy-first (no cloud telemetry).

## Technical Constraints
*   **Sandboxing**: App Store restrictions may limit `task_policy` (throttling) and Accessibility API usage. Distribution likely needs to be outside Mac App Store (Notarized binary) for full functionality.
*   **Battery Impact**: Continuous inference must be minimized. The "Filter" layer is critical.
