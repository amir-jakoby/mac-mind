import SwiftUI

struct ChatMessage: Identifiable, Equatable {
    let id = UUID()
    let role: MessageRole
    let content: String
    let timestamp: Date
    var actions: [ChatAction]
    var isStreaming: Bool
    
    enum MessageRole {
        case user
        case assistant
        case system
    }
    
    init(role: MessageRole, content: String, actions: [ChatAction] = [], isStreaming: Bool = false) {
        self.role = role
        self.content = content
        self.timestamp = Date()
        self.actions = actions
        self.isStreaming = isStreaming
    }
}

struct ChatAction: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let icon: String
    let style: ActionStyle
    let action: ActionType
    
    enum ActionStyle {
        case primary
        case secondary
        case destructive
    }
    
    enum ActionType: Equatable {
        case kill(pid: pid_t)
        case throttle(pid: pid_t)
        case dismiss
        case showDetails
        case custom(String)
    }
    
    static func == (lhs: ChatAction, rhs: ChatAction) -> Bool {
        lhs.id == rhs.id
    }
}

struct ChatView: View {
    @ObservedObject var viewModel: MacMindViewModel
    @State private var inputText = ""
    @State private var messages: [ChatMessage] = []
    @FocusState private var isInputFocused: Bool
    
    private let suggestedQueries = [
        "Why is my Mac slow?",
        "What's using CPU?",
        "Should I restart?"
    ]
    
    var body: some View {
        VStack(spacing: 0) {
            chatHeader
            
            Divider()
            
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(messages) { message in
                            MessageBubble(message: message, onAction: handleAction)
                        }
                    }
                    .padding()
                }
                .onChange(of: messages.count) { _ in
                    if let lastMessage = messages.last {
                        withAnimation {
                            proxy.scrollTo(lastMessage.id, anchor: .bottom)
                        }
                    }
                }
            }
            
            if messages.isEmpty {
                suggestionsView
            }
            
            Divider()
            
            inputBar
        }
        .onAppear {
            addWelcomeMessage()
        }
    }
    
    private var chatHeader: some View {
        HStack {
            Image(systemName: "brain")
                .foregroundColor(.purple)
            Text("MacMind")
                .font(.headline)
            Spacer()
            statusIndicator
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
    }
    
    private var statusIndicator: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(viewModel.aiConnected ? Color.green : Color.red)
                .frame(width: 8, height: 8)
            Text(viewModel.aiConnected ? "AI Ready" : "Offline")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }
    
    private var suggestionsView: some View {
        VStack(spacing: 8) {
            Text("Try asking:")
                .font(.caption)
                .foregroundColor(.secondary)
            
            ForEach(suggestedQueries, id: \.self) { query in
                Button(action: { sendMessage(query) }) {
                    Text(query)
                        .font(.subheadline)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.secondary.opacity(0.1))
                        .cornerRadius(16)
                }
                .buttonStyle(.plain)
            }
        }
        .padding()
    }
    
    private var inputBar: some View {
        HStack(spacing: 8) {
            TextField("Ask about your Mac...", text: $inputText)
                .textFieldStyle(.plain)
                .focused($isInputFocused)
                .onSubmit {
                    sendMessage(inputText)
                }
            
            Button(action: { sendMessage(inputText) }) {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.title2)
                    .foregroundColor(inputText.isEmpty ? .secondary : .accentColor)
            }
            .buttonStyle(.plain)
            .disabled(inputText.isEmpty)
        }
        .padding()
    }
    
    private func addWelcomeMessage() {
        let welcomeMessage = ChatMessage(
            role: .assistant,
            content: "Hi! I'm monitoring your Mac. Ask me anything about system performance or let me help diagnose issues."
        )
        messages.append(welcomeMessage)
    }
    
    private func sendMessage(_ text: String) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        
        let userMessage = ChatMessage(role: .user, content: text)
        messages.append(userMessage)
        inputText = ""
        
        processQuery(text)
    }
    
    private func processQuery(_ query: String) {
        let streamingMessage = ChatMessage(
            role: .assistant,
            content: "Analyzing...",
            isStreaming: true
        )
        messages.append(streamingMessage)
        
        Task {
            await generateResponse(for: query)
        }
    }
    
    private func generateResponse(for query: String) async {
        guard messages.last?.isStreaming == true else { return }
        
        let response: ChatMessage
        
        if viewModel.aiConnected {
            response = await queryGemini(query)
        } else {
            response = await generateLocalResponse(for: query)
        }
        
        await MainActor.run {
            if let index = messages.lastIndex(where: { $0.isStreaming }) {
                messages[index] = response
            }
        }
    }
    
    private func queryGemini(_ query: String) async -> ChatMessage {
        let state = ChatSystemState(
            cpuPercent: viewModel.systemCPU,
            memoryPercent: viewModel.systemMemory,
            topProcesses: viewModel.topProcesses
        )
        
        do {
            let geminiResponse = try await GeminiClient().chat(query: query, systemState: state)
            
            var actions: [ChatAction] = []
            if let targetProcess = geminiResponse.targetProcess,
               let process = viewModel.topProcesses.first(where: { $0.name == targetProcess }) {
                switch geminiResponse.suggestedAction {
                case .kill:
                    actions.append(ChatAction(
                        title: "Kill \(targetProcess)",
                        icon: "xmark.circle",
                        style: .destructive,
                        action: .kill(pid: process.pid)
                    ))
                case .throttle:
                    actions.append(ChatAction(
                        title: "Throttle \(targetProcess)",
                        icon: "tortoise",
                        style: .secondary,
                        action: .throttle(pid: process.pid)
                    ))
                default:
                    break
                }
            }
            
            return ChatMessage(
                role: .assistant,
                content: geminiResponse.text,
                actions: actions
            )
        } catch GeminiClient.GeminiError.missingAPIKey {
            return ChatMessage(
                role: .assistant,
                content: "Please configure your Gemini API key in Settings to enable AI chat."
            )
        } catch GeminiClient.GeminiError.rateLimited {
            return ChatMessage(
                role: .assistant,
                content: "Rate limited. Please try again in a moment."
            )
        } catch {
            return await generateLocalResponse(for: query)
        }
    }
    
    private func generateLocalResponse(for query: String) async -> ChatMessage {
        let lowercasedQuery = query.lowercased()
        
        if lowercasedQuery.contains("slow") || lowercasedQuery.contains("performance") {
            return await analyzePerformance()
        } else if lowercasedQuery.contains("cpu") {
            return await analyzeCPU()
        } else if lowercasedQuery.contains("memory") || lowercasedQuery.contains("ram") {
            return await analyzeMemory()
        } else if lowercasedQuery.contains("restart") || lowercasedQuery.contains("reboot") {
            return ChatMessage(
                role: .assistant,
                content: "Based on current metrics, a restart isn't necessary. Your system is running normally with \(Int(viewModel.systemCPU))% CPU and \(Int(viewModel.systemMemory))% memory usage."
            )
        } else {
            return ChatMessage(
                role: .assistant,
                content: "I can help you understand what's happening on your Mac. Try asking about CPU usage, memory consumption, or why your Mac might be running slow.\n\n*Note: Configure Gemini API key in Settings for AI-powered responses.*"
            )
        }
    }
    
    private func analyzePerformance() async -> ChatMessage {
        let cpu = viewModel.systemCPU
        let memory = viewModel.systemMemory
        let topProcess = viewModel.topProcesses.first
        
        var content = "Here's what I found:\n\n"
        content += "• CPU: \(Int(cpu))%\n"
        content += "• Memory: \(Int(memory))%\n"
        
        var actions: [ChatAction] = []
        
        if let process = topProcess, process.cpuUsage > 50 {
            content += "\n**\(process.name)** is using significant resources (\(Int(process.cpuUsage))% CPU)."
            actions = [
                ChatAction(title: "Throttle", icon: "tortoise", style: .secondary, action: .throttle(pid: process.pid)),
                ChatAction(title: "Kill", icon: "xmark.circle", style: .destructive, action: .kill(pid: process.pid))
            ]
        } else if cpu < 30 && memory < 70 {
            content += "\nYour Mac is running smoothly!"
        } else {
            content += "\nSystem is under moderate load but operating normally."
        }
        
        return ChatMessage(role: .assistant, content: content, actions: actions)
    }
    
    private func analyzeCPU() async -> ChatMessage {
        let cpu = viewModel.systemCPU
        let topProcesses = viewModel.topProcesses.prefix(3)
        
        var content = "CPU Usage: \(Int(cpu))%\n\nTop processes:\n"
        
        for process in topProcesses {
            content += "• \(process.name): \(Int(process.cpuUsage))%\n"
        }
        
        var actions: [ChatAction] = []
        if let topProcess = topProcesses.first, topProcess.cpuUsage > 30 {
            actions = [
                ChatAction(title: "Kill \(topProcess.name)", icon: "xmark.circle", style: .destructive, action: .kill(pid: topProcess.pid))
            ]
        }
        
        return ChatMessage(role: .assistant, content: content, actions: actions)
    }
    
    private func analyzeMemory() async -> ChatMessage {
        let memory = viewModel.systemMemory
        let topProcesses = viewModel.topProcesses.prefix(3)
        
        var content = "Memory Usage: \(Int(memory))%\n\nTop memory consumers:\n"
        
        for process in topProcesses {
            content += "• \(process.name): \(process.memoryBytes / 1024 / 1024) MB\n"
        }
        
        if memory > 80 {
            content += "\n⚠️ Memory pressure is high. Consider closing some apps."
        }
        
        return ChatMessage(role: .assistant, content: content)
    }
    
    private func handleAction(_ action: ChatAction) {
        switch action.action {
        case .kill(let pid):
            Task {
                await viewModel.killProcess(pid)
                let confirmMessage = ChatMessage(
                    role: .system,
                    content: "Process terminated."
                )
                await MainActor.run {
                    messages.append(confirmMessage)
                }
            }
        case .throttle(let pid):
            Task {
                do {
                    try await ActionExecutor().throttleProcess(pid: pid)
                    let confirmMessage = ChatMessage(
                        role: .system,
                        content: "Process throttled."
                    )
                    await MainActor.run {
                        messages.append(confirmMessage)
                    }
                } catch {}
            }
        case .dismiss:
            viewModel.dismissAlert()
        case .showDetails:
            break
        case .custom:
            break
        }
    }
}

struct MessageBubble: View {
    let message: ChatMessage
    let onAction: (ChatAction) -> Void
    
    var body: some View {
        HStack {
            if message.role == .user {
                Spacer()
            }
            
            VStack(alignment: message.role == .user ? .trailing : .leading, spacing: 8) {
                if message.isStreaming {
                    HStack(spacing: 4) {
                        Text(message.content)
                        ProgressView()
                            .scaleEffect(0.7)
                    }
                    .padding(12)
                    .background(bubbleBackground)
                    .cornerRadius(16)
                } else {
                    Text(LocalizedStringKey(message.content))
                        .padding(12)
                        .background(bubbleBackground)
                        .cornerRadius(16)
                }
                
                if !message.actions.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(message.actions) { action in
                            ActionButton(action: action, onTap: { onAction(action) })
                        }
                    }
                }
            }
            
            if message.role != .user {
                Spacer()
            }
        }
    }
    
    private var bubbleBackground: Color {
        switch message.role {
        case .user:
            return .accentColor.opacity(0.2)
        case .assistant:
            return .secondary.opacity(0.1)
        case .system:
            return .yellow.opacity(0.1)
        }
    }
}

struct ActionButton: View {
    let action: ChatAction
    let onTap: () -> Void
    
    var body: some View {
        Button(action: onTap) {
            Label(action.title, systemImage: action.icon)
                .font(.caption)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(buttonBackground)
                .foregroundColor(buttonForeground)
                .cornerRadius(12)
        }
        .buttonStyle(.plain)
    }
    
    private var buttonBackground: Color {
        switch action.style {
        case .primary:
            return .accentColor
        case .secondary:
            return .secondary.opacity(0.2)
        case .destructive:
            return .red.opacity(0.2)
        }
    }
    
    private var buttonForeground: Color {
        switch action.style {
        case .primary:
            return .white
        case .secondary:
            return .primary
        case .destructive:
            return .red
        }
    }
}
