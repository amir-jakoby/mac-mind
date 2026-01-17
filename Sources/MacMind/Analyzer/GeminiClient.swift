import Foundation

actor GeminiClient: LLMAnalyzing {
    
    private let apiKey: String
    private let model: String
    private let baseURL: URL
    private let session: URLSession
    private let heuristics = LocalHeuristics()
    private let knowledge = ProcessKnowledge.shared
    
    enum GeminiError: Error {
        case missingAPIKey
        case requestFailed(String)
        case invalidResponse
        case rateLimited
        case serverError(Int)
    }
    
    init(
        apiKey: String? = nil,
        model: String = "gemini-2.0-flash"
    ) {
        self.apiKey = apiKey ?? ProcessInfo.processInfo.environment["GEMINI_API_KEY"] ?? ""
        self.model = model
        self.baseURL = URL(string: "https://generativelanguage.googleapis.com/v1beta/models")!
        
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        self.session = URLSession(configuration: config)
    }
    
    func analyze(anomaly: AnomalyReport, history: [SystemSnapshot]) async throws -> AnalysisResult {
        guard !apiKey.isEmpty else {
            throw GeminiError.missingAPIKey
        }
        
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
        
        let prompt = buildPrompt(for: anomaly, history: history, heuristicContext: heuristicResult)
        let response = try await generate(prompt: prompt)
        return parseResponse(response, anomaly: anomaly)
    }
    
    func checkConnection() async -> Bool {
        guard !apiKey.isEmpty else { return false }
        
        let url = baseURL
            .appendingPathComponent("\(model):generateContent")
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 5
        
        let body: [String: Any] = [
            "contents": [
                ["parts": [["text": "ping"]]]
            ],
            "generationConfig": [
                "maxOutputTokens": 5
            ]
        ]
        
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        
        do {
            let (_, response) = try await session.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else { return false }
            return httpResponse.statusCode == 200
        } catch {
            return false
        }
    }
    
    private func buildPrompt(
        for anomaly: AnomalyReport,
        history: [SystemSnapshot],
        heuristicContext: HeuristicResult
    ) -> String {
        let current = history.last
        let trend = current.map { heuristics.calculateTrend(current: $0, history: history) }
        
        var memorySection = ""
        if let mem = anomaly.memory {
            memorySection = """
            Memory: \(formatBytes(mem.used))/\(formatBytes(mem.total)) (\(String(format: "%.1f", mem.usedPercent))%)
            Active: \(formatBytes(mem.active)), Wired: \(formatBytes(mem.wired)), Compressed: \(formatBytes(mem.compressed))
            Swap: \(formatBytes(mem.swapUsed))
            """
        }
        
        var loadSection = ""
        if let load = anomaly.loadAverages {
            loadSection = "Load: \(String(format: "%.2f", load.oneMinute)), \(String(format: "%.2f", load.fiveMinute)), \(String(format: "%.2f", load.fifteenMinute))"
        }
        
        var trendSection = ""
        if let trend = trend {
            trendSection = "Trend: \(heuristics.formatTrendForPrompt(trend: trend))"
        }
        
        var processList = ""
        for (process, info) in heuristicContext.knownProcessInfo.prefix(12) {
            processList += heuristics.formatProcessWithContext(process, info: info) + "\n"
        }
        
        return """
        Analyze this macOS system state. You are an expert performance analyst.

        SYSTEM STATE:
        CPU: \(String(format: "%.1f", anomaly.systemCPU))% | Memory: \(String(format: "%.1f", anomaly.systemMemory))%
        Alert: \(anomaly.reason)
        \(trendSection)
        \(memorySection)
        \(loadSection)

        TOP PROCESSES (with macOS context):
        \(processList)
        
        GUIDELINES:
        - [Action: neverKill] = critical system process
        - [Action: canThrottle] = safe to pause
        - [Action: canKill] = safe to terminate
        - Consider process runtime and trends
        
        Respond with JSON analysis.
        """
    }
    
    private func generate(prompt: String) async throws -> [String: Any] {
        let url = baseURL.appendingPathComponent("\(model):generateContent")
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        
        let jsonSchema: [String: Any] = [
            "type": "object",
            "properties": [
                "memoryAnalysis": [
                    "type": "object",
                    "properties": [
                        "status": ["type": "string", "enum": ["critical", "warning", "healthy"]],
                        "summary": ["type": "string"],
                        "concerns": ["type": "array", "items": ["type": "string"]]
                    ],
                    "required": ["status", "summary", "concerns"]
                ],
                "cpuAnalysis": [
                    "type": "object",
                    "properties": [
                        "status": ["type": "string", "enum": ["critical", "warning", "healthy"]],
                        "summary": ["type": "string"],
                        "concerns": ["type": "array", "items": ["type": "string"]]
                    ],
                    "required": ["status", "summary", "concerns"]
                ],
                "topConsumers": [
                    "type": "array",
                    "items": [
                        "type": "object",
                        "properties": [
                            "name": ["type": "string"],
                            "memory": ["type": "string"],
                            "note": ["type": "string"]
                        ],
                        "required": ["name", "memory"]
                    ]
                ],
                "anomalies": [
                    "type": "array",
                    "items": [
                        "type": "object",
                        "properties": [
                            "severity": ["type": "string", "enum": ["critical", "high", "moderate", "low"]],
                            "description": ["type": "string"]
                        ],
                        "required": ["severity", "description"]
                    ]
                ],
                "recommendations": [
                    "type": "array",
                    "items": [
                        "type": "object",
                        "properties": [
                            "priority": ["type": "integer"],
                            "action": ["type": "string"]
                        ],
                        "required": ["priority", "action"]
                    ]
                ],
                "overallStatus": ["type": "string", "enum": ["critical", "warning", "healthy"]],
                "explanation": ["type": "string"]
            ],
            "required": ["memoryAnalysis", "cpuAnalysis", "overallStatus", "explanation"]
        ]
        
        let body: [String: Any] = [
            "contents": [
                ["parts": [["text": prompt]]]
            ],
            "generationConfig": [
                "responseMimeType": "application/json",
                "responseSchema": jsonSchema,
                "temperature": 0.1,
                "maxOutputTokens": 1500
            ]
        ]
        
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        
        let (data, response) = try await session.data(for: request)
        
        guard let httpResponse = response as? HTTPURLResponse else {
            throw GeminiError.invalidResponse
        }
        
        switch httpResponse.statusCode {
        case 200:
            break
        case 429:
            throw GeminiError.rateLimited
        case 500...599:
            throw GeminiError.serverError(httpResponse.statusCode)
        default:
            let errorBody = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw GeminiError.requestFailed("Status \(httpResponse.statusCode): \(errorBody)")
        }
        
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let firstCandidate = candidates.first,
              let content = firstCandidate["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]],
              let firstPart = parts.first,
              let text = firstPart["text"] as? String,
              let responseData = text.data(using: .utf8),
              let responseJson = try JSONSerialization.jsonObject(with: responseData) as? [String: Any] else {
            throw GeminiError.invalidResponse
        }
        
        return responseJson
    }
    
    private func parseResponse(_ json: [String: Any], anomaly: AnomalyReport) -> AnalysisResult {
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
            confidence: 0.9,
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
    
    private func formatBytes(_ bytes: UInt64) -> String {
        let gb = Double(bytes) / 1_073_741_824
        if gb >= 1.0 { return String(format: "%.1f GB", gb) }
        let mb = Double(bytes) / 1_048_576
        return String(format: "%.0f MB", mb)
    }
    
    func chat(query: String, systemState: ChatSystemState) async throws -> ChatResponse {
        guard !apiKey.isEmpty else {
            throw GeminiError.missingAPIKey
        }
        
        let prompt = buildChatPrompt(query: query, state: systemState)
        let response = try await generateChat(prompt: prompt)
        return response
    }
    
    private func buildChatPrompt(query: String, state: ChatSystemState) -> String {
        var processInfo = ""
        for process in state.topProcesses.prefix(5) {
            let knownInfo = knowledge.lookup(process.name)
            let desc = knownInfo?.description ?? "Unknown process"
            processInfo += "- \(process.name): CPU \(String(format: "%.1f", process.cpuUsage))%, Memory \(formatBytes(process.memoryBytes)) [\(desc)]\n"
        }
        
        return """
        You are MacMind, an AI assistant helping users understand their Mac's performance.
        Be concise, helpful, and actionable. Use markdown for formatting.
        
        CURRENT SYSTEM STATE:
        - CPU: \(String(format: "%.1f", state.cpuPercent))%
        - Memory: \(String(format: "%.1f", state.memoryPercent))%
        
        TOP PROCESSES:
        \(processInfo)
        
        USER QUESTION: \(query)
        
        Respond helpfully. If recommending to kill/throttle a process, include the exact process name.
        Keep response under 150 words.
        """
    }
    
    private func generateChat(prompt: String) async throws -> ChatResponse {
        let url = baseURL.appendingPathComponent("\(model):generateContent")
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        
        let jsonSchema: [String: Any] = [
            "type": "object",
            "properties": [
                "response": ["type": "string"],
                "suggestedAction": [
                    "type": "string",
                    "enum": ["none", "kill", "throttle", "restart_app", "free_memory"]
                ],
                "targetProcess": ["type": "string"],
                "confidence": ["type": "number"]
            ],
            "required": ["response", "suggestedAction"]
        ]
        
        let body: [String: Any] = [
            "contents": [
                ["parts": [["text": prompt]]]
            ],
            "generationConfig": [
                "responseMimeType": "application/json",
                "responseSchema": jsonSchema,
                "temperature": 0.3,
                "maxOutputTokens": 500
            ]
        ]
        
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        
        let (data, response) = try await session.data(for: request)
        
        guard let httpResponse = response as? HTTPURLResponse else {
            throw GeminiError.invalidResponse
        }
        
        switch httpResponse.statusCode {
        case 200:
            break
        case 429:
            throw GeminiError.rateLimited
        case 500...599:
            throw GeminiError.serverError(httpResponse.statusCode)
        default:
            let errorBody = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw GeminiError.requestFailed("Status \(httpResponse.statusCode): \(errorBody)")
        }
        
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let firstCandidate = candidates.first,
              let content = firstCandidate["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]],
              let firstPart = parts.first,
              let text = firstPart["text"] as? String,
              let responseData = text.data(using: .utf8),
              let responseJson = try JSONSerialization.jsonObject(with: responseData) as? [String: Any] else {
            throw GeminiError.invalidResponse
        }
        
        let responseText = responseJson["response"] as? String ?? "I couldn't generate a response."
        let actionStr = responseJson["suggestedAction"] as? String ?? "none"
        let targetProcess = responseJson["targetProcess"] as? String
        let confidence = responseJson["confidence"] as? Double ?? 0.5
        
        let action: ChatSuggestedAction
        switch actionStr {
        case "kill": action = .kill
        case "throttle": action = .throttle
        case "restart_app": action = .restartApp
        case "free_memory": action = .freeMemory
        default: action = .none
        }
        
        return ChatResponse(
            text: responseText,
            suggestedAction: action,
            targetProcess: targetProcess,
            confidence: confidence
        )
    }
}

struct ChatSystemState {
    let cpuPercent: Double
    let memoryPercent: Double
    let topProcesses: [AppProcess]
}

struct ChatResponse {
    let text: String
    let suggestedAction: ChatSuggestedAction
    let targetProcess: String?
    let confidence: Double
}

enum ChatSuggestedAction {
    case none
    case kill
    case throttle
    case restartApp
    case freeMemory
}
