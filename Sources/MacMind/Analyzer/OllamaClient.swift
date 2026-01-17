import Foundation

protocol LLMAnalyzing: Sendable {
    func analyze(anomaly: AnomalyReport, history: [SystemSnapshot]) async throws -> AnalysisResult
    func checkConnection() async -> Bool
}

actor OllamaClient: LLMAnalyzing {
    
    private let baseURL: URL
    private let model: String
    private let session: URLSession
    private let heuristics = LocalHeuristics()
    private let knowledge = ProcessKnowledge.shared
    
    enum OllamaError: Error {
        case invalidURL
        case requestFailed(String)
        case invalidResponse
        case parsingFailed
        case ollamaNotRunning
    }
    
    init(
        baseURL: URL = URL(string: "http://localhost:11434")!,
        model: String = "qwen2.5:7b"
    ) {
        self.baseURL = baseURL
        self.model = model
        
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 60
        self.session = URLSession(configuration: config)
    }
    
    func analyze(anomaly: AnomalyReport, history: [SystemSnapshot]) async throws -> AnalysisResult {
        let current = history.last ?? SystemSnapshot(
            timestamp: Date(),
            systemCPU: anomaly.systemCPU,
            memory: anomaly.memory ?? MemoryInfo(total: 0, used: 0, free: 0, active: 0, inactive: 0, wired: 0, compressed: 0, swapUsed: 0),
            loadAverages: anomaly.loadAverages ?? LoadAverages(oneMinute: 0, fiveMinute: 0, fifteenMinute: 0),
            processes: anomaly.topOffenders
        )
        
        let heuristicResult = heuristics.analyze(current: current, history: history, report: anomaly)
        
        if heuristicResult.canHandleLocally, let explanation = heuristicResult.explanation {
            return AnalysisResult(
                explanation: explanation,
                recommendation: heuristicResult.recommendation,
                targetProcessName: anomaly.topOffenders.first?.name,
                targetPID: anomaly.topOffenders.first?.pid,
                confidence: heuristicResult.confidence,
                detailedAnalysis: nil
            )
        }
        
        let prompt = buildEnhancedPrompt(for: anomaly, history: history, heuristicContext: heuristicResult)
        let response = try await generate(prompt: prompt)
        return parseResponse(response, anomaly: anomaly)
    }
    
    func checkConnection() async -> Bool {
        let url = baseURL.appendingPathComponent("api/tags")
        var request = URLRequest(url: url)
        request.timeoutInterval = 3
        
        do {
            let (_, response) = try await session.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else { return false }
            return httpResponse.statusCode == 200
        } catch {
            return false
        }
    }
    
    private func buildEnhancedPrompt(
        for anomaly: AnomalyReport,
        history: [SystemSnapshot],
        heuristicContext: HeuristicResult
    ) -> String {
        let current = history.last
        let trend = current.map { heuristics.calculateTrend(current: $0, history: history) }
        
        var memorySection = ""
        if let mem = anomaly.memory {
            memorySection = """
            Memory Details:
            - Total RAM: \(formatBytes(mem.total))
            - Used: \(formatBytes(mem.used)) (\(String(format: "%.1f", mem.usedPercent))%)
            - Free: \(formatBytes(mem.free))
            - Active: \(formatBytes(mem.active))
            - Wired: \(formatBytes(mem.wired))
            - Compressed: \(formatBytes(mem.compressed))
            - Swap Used: \(formatBytes(mem.swapUsed))
            """
        }
        
        var loadSection = ""
        if let load = anomaly.loadAverages {
            loadSection = "Load Averages: \(String(format: "%.2f", load.oneMinute)), \(String(format: "%.2f", load.fiveMinute)), \(String(format: "%.2f", load.fifteenMinute))"
        }
        
        var trendSection = ""
        if let trend = trend {
            trendSection = "Trend: \(heuristics.formatTrendForPrompt(trend: trend))"
        }
        
        var processList = ""
        for (process, info) in heuristicContext.knownProcessInfo.prefix(15) {
            processList += heuristics.formatProcessWithContext(process, info: info) + "\n"
        }
        
        return """
        You are an expert macOS performance analyst. Analyze this system state.

        CURRENT STATE:
        - CPU Usage: \(String(format: "%.1f", anomaly.systemCPU))%
        - Memory Usage: \(String(format: "%.1f", anomaly.systemMemory))%
        - Alert Reason: \(anomaly.reason)
        
        \(trendSection)
        
        \(memorySection)
        
        \(loadSection)

        TOP PROCESSES (with context from macOS process database):
        \(processList)
        
        IMPORTANT GUIDELINES:
        - Process descriptions and [Likely: ...] hints come from a verified macOS database
        - [Action: neverKill] means the process is critical to system stability
        - [Action: canThrottle] means you can safely pause it temporarily
        - [Action: canKill] means safe to terminate if needed
        - Consider process runtime - newly started processes may still be initializing
        - Look for patterns: multiple related processes, parent-child relationships
        
        Provide analysis as JSON:
        {
          "memoryAnalysis": {"status": "critical|warning|healthy", "summary": "1-2 sentences", "concerns": ["specific issues"]},
          "cpuAnalysis": {"status": "critical|warning|healthy", "summary": "1-2 sentences", "concerns": ["specific issues"]},
          "topConsumers": [{"name": "process", "memory": "X GB", "note": "context if concerning"}],
          "anomalies": [{"severity": "critical|high|moderate|low", "description": "what's wrong"}],
          "recommendations": [{"priority": 1, "action": "specific actionable step"}],
          "overallStatus": "critical|warning|healthy",
          "explanation": "2-3 sentence summary for the user"
        }
        
        Respond with ONLY valid JSON, no markdown.
        """
    }
    
    private func generate(prompt: String) async throws -> String {
        let url = baseURL.appendingPathComponent("api/generate")
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        
        let body: [String: Any] = [
            "model": model,
            "prompt": prompt,
            "stream": false,
            "options": [
                "temperature": 0.1,
                "num_predict": 1500
            ]
        ]
        
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        
        let (data, response) = try await session.data(for: request)
        
        guard let httpResponse = response as? HTTPURLResponse else {
            throw OllamaError.invalidResponse
        }
        
        guard httpResponse.statusCode == 200 else {
            let errorBody = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw OllamaError.requestFailed("Status \(httpResponse.statusCode): \(errorBody)")
        }
        
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let responseText = json["response"] as? String else {
            throw OllamaError.invalidResponse
        }
        
        return responseText
    }
    
    private func parseResponse(_ response: String, anomaly: AnomalyReport) -> AnalysisResult {
        let cleaned = response
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "```json", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        
        guard let data = cleaned.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return makeFallbackResult(from: anomaly, explanation: response)
        }
        
        let explanation = json["explanation"] as? String ?? "Analysis complete."
        let overallStatusStr = json["overallStatus"] as? String ?? "healthy"
        let overallStatus = parseHealthStatus(overallStatusStr)
        
        let memoryAnalysis = parseResourceAnalysis(json["memoryAnalysis"] as? [String: Any])
        let cpuAnalysis = parseResourceAnalysis(json["cpuAnalysis"] as? [String: Any])
        let topConsumers = parseConsumers(json["topConsumers"] as? [[String: Any]])
        let anomalies = parseAnomalies(json["anomalies"] as? [[String: Any]])
        let recommendations = parseRecommendations(json["recommendations"] as? [[String: Any]])
        
        let detailed = DetailedAnalysis(
            memoryAnalysis: memoryAnalysis,
            cpuAnalysis: cpuAnalysis,
            topConsumers: topConsumers,
            anomalies: anomalies,
            recommendations: recommendations,
            overallStatus: overallStatus,
            explanation: explanation,
            timestamp: Date()
        )
        
        let targetProcess = topConsumers.first?.name
        let targetPID = anomaly.topOffenders.first { $0.name == targetProcess }?.pid
        let safeAction = targetProcess.flatMap { knowledge.getRecommendedAction($0) } ?? .askUser
        
        let recommendation: RecommendedAction
        switch (overallStatus, safeAction) {
        case (.critical, .canKill): recommendation = .kill
        case (.critical, .canThrottle): recommendation = .throttle
        case (.critical, _): recommendation = .askUser
        case (.warning, .canKill): recommendation = .askUser
        case (.warning, .canThrottle): recommendation = .throttle
        default: recommendation = .ignore
        }
        
        return AnalysisResult(
            explanation: explanation,
            recommendation: recommendation,
            targetProcessName: targetProcess,
            targetPID: targetPID,
            confidence: 0.85,
            detailedAnalysis: detailed
        )
    }
    
    private func parseHealthStatus(_ str: String) -> HealthStatus {
        switch str.lowercased() {
        case "critical": return .critical
        case "warning": return .warning
        default: return .healthy
        }
    }
    
    private func parseResourceAnalysis(_ json: [String: Any]?) -> ResourceAnalysis {
        guard let json = json else {
            return ResourceAnalysis(status: .healthy, summary: "No data", concerns: [])
        }
        let status = parseHealthStatus(json["status"] as? String ?? "healthy")
        let summary = json["summary"] as? String ?? ""
        let concerns = json["concerns"] as? [String] ?? []
        return ResourceAnalysis(status: status, summary: summary, concerns: concerns)
    }
    
    private func parseConsumers(_ json: [[String: Any]]?) -> [ConsumerInfo] {
        guard let json = json else { return [] }
        return json.compactMap { item in
            guard let name = item["name"] as? String,
                  let memory = item["memory"] as? String else { return nil }
            return ConsumerInfo(name: name, memory: memory, note: item["note"] as? String)
        }
    }
    
    private func parseAnomalies(_ json: [[String: Any]]?) -> [AnomalyInfo] {
        guard let json = json else { return [] }
        return json.compactMap { item in
            guard let severity = item["severity"] as? String,
                  let description = item["description"] as? String else { return nil }
            return AnomalyInfo(severity: severity, description: description)
        }
    }
    
    private func parseRecommendations(_ json: [[String: Any]]?) -> [RecommendationInfo] {
        guard let json = json else { return [] }
        return json.compactMap { item in
            guard let action = item["action"] as? String else { return nil }
            let priority = item["priority"] as? Int ?? 99
            return RecommendationInfo(priority: priority, action: action)
        }.sorted { $0.priority < $1.priority }
    }
    
    private func makeFallbackResult(from anomaly: AnomalyReport, explanation: String) -> AnalysisResult {
        let topProcess = anomaly.topOffenders.first
        return AnalysisResult(
            explanation: explanation.prefix(200).description,
            recommendation: .askUser,
            targetProcessName: topProcess?.name,
            targetPID: topProcess?.pid,
            confidence: 0.3,
            detailedAnalysis: nil
        )
    }
    
    private func formatBytes(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / 1_073_741_824
        if gb >= 1.0 {
            return String(format: "%.1f GB", gb)
        }
        let mb = Double(bytes) / 1_048_576
        return String(format: "%.0f MB", mb)
    }
}
