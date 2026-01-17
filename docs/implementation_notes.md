# Implementation Notes

## Phase 2 Completed

### What's Implemented

1. **ProcessMonitor** (`Sources/MacMind/Monitor/`)
   - Native `libproc` wrapper for process enumeration
   - CPU usage calculation via delta sampling
   - Memory stats via `vm_statistics64`
   - System CPU via `host_statistics`

2. **AnomalyDetector** (`Sources/MacMind/Detector/`)
   - Static thresholds: critical (95%), high (85%), medium (75%)
   - MAD-based dynamic thresholds (3x deviation from median)
   - 60-second cooldown between alerts
   - Top offenders tracking

3. **OllamaClient** (`Sources/MacMind/Analyzer/`)
   - HTTP client for local Ollama API
   - Structured JSON prompts
   - Response parsing with fallback
   - Configurable model (default: llama3.2:1b)

4. **ActionExecutor** (`Sources/MacMind/Actions/`)
   - Safe process termination (SIGTERM → SIGKILL)
   - Protected process whitelist
   - PID validation

5. **Menu Bar UI** (`Sources/MacMind/UI/`)
   - SwiftUI MenuBarExtra
   - Real-time CPU/Memory display
   - Alert cards with LLM analysis
   - Kill/Throttle action buttons

### Tests

- 15 unit tests passing
- ProcessMonitor integration tests
- AnomalyDetector unit tests with mock data

### Known Limitations

1. **No Accessibility API**: Browser tab attribution not implemented (Phase 3)
2. **No Endpoint Security**: Using polling instead of ES events (Phase 3)
3. **No Baseline Storage**: Per-app learning not implemented (Phase 3)
4. **Throttling**: Uses kill instead of `task_policy` (requires entitlements)

### How to Test

```bash
# Create CPU spike
yes > /dev/null &

# Watch MacMind detect and alert

# Kill the spike
killall yes
```

### Next Steps (Phase 3)

1. Implement Accessibility API for window title reading
2. Add SQLite baseline storage per-app
3. Integrate Endpoint Security framework
4. Replace Ollama with MLX for in-process inference
