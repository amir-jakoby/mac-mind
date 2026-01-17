import SwiftUI

struct ContentView: View {
    @ObservedObject var viewModel: MacMindViewModel
    @State private var hoveredProcess: pid_t?
    @State private var sortByMemory: Bool = true
    @State private var showingReport: Bool = false
    @State private var selectedTab: ContentTab = .dashboard
    
    enum ContentTab {
        case dashboard
        case chat
    }
    
    var body: some View {
        VStack(spacing: 0) {
            tabSelector
            
            switch selectedTab {
            case .dashboard:
                dashboardView
            case .chat:
                ChatView(viewModel: viewModel)
            }
        }
        .frame(width: 320)
        .background(Color(nsColor: .windowBackgroundColor))
    }
    
    private var tabSelector: some View {
        HStack(spacing: 0) {
            TabButton(title: "Dashboard", icon: "gauge", isSelected: selectedTab == .dashboard) {
                selectedTab = .dashboard
            }
            TabButton(title: "Chat", icon: "bubble.left.and.bubble.right", isSelected: selectedTab == .chat) {
                selectedTab = .chat
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
    
    private var dashboardView: some View {
        VStack(spacing: 0) {
            headerSection
            metricsSection
            
            if let error = viewModel.errorMessage {
                ErrorBanner(message: error)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
            }
            
            if let alert = viewModel.currentAlert, alert.isAnomaly {
                AlertCardView(
                    report: alert,
                    analysis: viewModel.analysisResult,
                    isAnalyzing: viewModel.isAnalyzing,
                    onDismiss: viewModel.dismissAlert,
                    onExecute: { Task { await viewModel.executeRecommendation() } },
                    onKill: { pid in Task { await viewModel.killProcess(pid) } }
                )
                .padding(.horizontal, 16)
                .padding(.top, 12)
            }
            
            aiSection
            processListSection
            footerSection
        }
    }
    
    private var headerSection: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Image(systemName: "brain")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text("MacMind")
                        .font(.system(size: 14, weight: .semibold))
                }
                Text("System Monitor")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.tertiary)
            }
            
            Spacer()
            
            HStack(spacing: 6) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 8, height: 8)
                    .shadow(color: statusColor.opacity(0.5), radius: 4)
                Text(statusText)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
    
    private var metricsSection: some View {
        HStack(spacing: 12) {
            MetricCard(
                icon: "cpu",
                label: "CPU Load",
                value: viewModel.systemCPU,
                color: cpuColor
            )
            MetricCard(
                icon: "memorychip",
                label: "RAM Used",
                value: viewModel.systemMemory,
                color: memColor
            )
        }
        .padding(.horizontal, 16)
    }
    
    private var aiSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(viewModel.aiConnected ? .purple : .secondary)
                    Text("AI Analysis")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                
                Spacer()
                
                HStack(spacing: 6) {
                    if let detailed = viewModel.analysisResult?.detailedAnalysis {
                        StatusPill(status: detailed.overallStatus)
                    } else {
                        Circle()
                            .fill(viewModel.aiConnected ? Color.green : Color.red)
                            .frame(width: 6, height: 6)
                        Text(viewModel.aiConnected ? "Ready" : (viewModel.hasAPIKey ? "Offline" : "No API Key"))
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.tertiary)
                    }
                    
                    Button(action: { viewModel.showingSettings = true }) {
                        Image(systemName: "gearshape")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            
            if viewModel.isAnalyzing {
                HStack(spacing: 8) {
                    ProgressView()
                        .scaleEffect(0.6)
                    Text("Analyzing system...")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 8)
            } else if let detailed = viewModel.analysisResult?.detailedAnalysis {
                VStack(alignment: .leading, spacing: 8) {
                    Text(detailed.explanation)
                        .font(.system(size: 11))
                        .foregroundStyle(.primary)
                        .lineLimit(3)
                    
                    if !detailed.anomalies.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(detailed.anomalies.prefix(2)) { anomaly in
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(severityColor(anomaly.severity))
                                        .frame(width: 6, height: 6)
                                    Text(anomaly.description)
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                    
                    HStack {
                        if let time = viewModel.lastInsightTime {
                            Text(time, style: .relative)
                                .font(.system(size: 9))
                                .foregroundStyle(.tertiary)
                        }
                        Spacer()
                        Button("View Report") {
                            showingReport = true
                        }
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.purple)
                        .buttonStyle(.plain)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(statusBackgroundColor(detailed.overallStatus))
                )
            }
            
            Button(action: { Task { await viewModel.analyzeNow() } }) {
                HStack(spacing: 6) {
                    Image(systemName: "wand.and.stars")
                        .font(.system(size: 11))
                    Text(viewModel.analysisResult?.detailedAnalysis != nil ? "Re-analyze" : "Analyze Now")
                        .font(.system(size: 11, weight: .medium))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(viewModel.aiConnected ? Color.purple.opacity(0.15) : Color.gray.opacity(0.1))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.purple.opacity(viewModel.aiConnected ? 0.3 : 0.1), lineWidth: 0.5)
                )
            }
            .buttonStyle(.plain)
            .disabled(!viewModel.aiConnected || viewModel.isAnalyzing)
            
            if !viewModel.hasAPIKey {
                Button(action: { viewModel.showingSettings = true }) {
                    HStack(spacing: 6) {
                        Image(systemName: "key")
                            .font(.system(size: 11))
                        Text("Configure API Key")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color.orange.opacity(0.15))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color.orange.opacity(0.3), lineWidth: 0.5)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .sheet(isPresented: $showingReport) {
            if let detailed = viewModel.analysisResult?.detailedAnalysis {
                ReportView(analysis: detailed)
            }
        }
        .sheet(isPresented: $viewModel.showingSettings) {
            SettingsView(viewModel: viewModel)
        }
    }
    
    private func severityColor(_ severity: String) -> Color {
        switch severity.lowercased() {
        case "critical": return .red
        case "high": return .orange
        case "moderate": return .yellow
        default: return .blue
        }
    }
    
    private func statusBackgroundColor(_ status: HealthStatus) -> Color {
        switch status {
        case .critical: return Color.red.opacity(0.1)
        case .warning: return Color.orange.opacity(0.1)
        case .healthy: return Color.green.opacity(0.1)
        }
    }
    
    private var processListSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Top Apps")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: $sortByMemory) {
                    Text("RAM").tag(true)
                    Text("CPU").tag(false)
                }
                .pickerStyle(.segmented)
                .frame(width: 100)
                .scaleEffect(0.85)
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            
            VStack(spacing: 2) {
                ForEach(topProcesses.prefix(5)) { process in
                    ProcessRowView(
                        process: process,
                        showMemory: sortByMemory,
                        isHovered: hoveredProcess == process.pid
                    )
                    .onHover { hovering in
                        withAnimation(.easeInOut(duration: 0.15)) {
                            hoveredProcess = hovering ? process.pid : nil
                        }
                    }
                }
            }
            .padding(.horizontal, 8)
        }
    }
    
    private var topProcesses: [AppProcess] {
        if sortByMemory {
            return viewModel.topProcesses.sorted { $0.memoryBytes > $1.memoryBytes }
        } else {
            return viewModel.topProcesses.sorted { $0.cpuUsage > $1.cpuUsage }
        }
    }
    
    private var footerSection: some View {
        HStack {
            Spacer()
            FooterButton(
                title: "Quit",
                icon: "power",
                isDestructive: true,
                action: { NSApplication.shared.terminate(nil) }
            )
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
    
    private var statusColor: Color {
        if viewModel.isAnalyzing { return .purple }
        if viewModel.currentAlert?.isAnomaly == true { return .red }
        if viewModel.systemCPU > 75 || viewModel.systemMemory > 80 { return .orange }
        return .green
    }
    
    private var statusText: String {
        if viewModel.isAnalyzing { return "Analyzing" }
        if viewModel.currentAlert?.isAnomaly == true { return "Alert" }
        if !viewModel.isMonitoring { return "Paused" }
        return "Healthy"
    }
    
    private var cpuColor: Color {
        if viewModel.systemCPU > 85 { return .red }
        if viewModel.systemCPU > 60 { return .orange }
        return .green
    }
    
    private var memColor: Color {
        if viewModel.systemMemory > 85 { return .red }
        if viewModel.systemMemory > 70 { return .orange }
        return .green
    }
}

struct MetricCard: View {
    let icon: String
    let label: String
    let value: Double
    let color: Color
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text(label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text("\(Int(value))")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(color)
                Text("%")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(color.opacity(0.7))
            }
            
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color(nsColor: .separatorColor).opacity(0.3))
                    RoundedRectangle(cornerRadius: 2)
                        .fill(color.gradient)
                        .frame(width: geo.size.width * min(value / 100, 1))
                }
            }
            .frame(height: 4)
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color(nsColor: .separatorColor).opacity(0.5), lineWidth: 0.5)
        )
    }
}

struct ProcessRowView: View {
    let process: AppProcess
    var showMemory: Bool = true
    var isHovered: Bool = false
    
    var body: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 4)
                .fill(barColor.gradient)
                .frame(width: 3, height: 24)
            
            Text(process.name)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .truncationMode(.middle)
            
            Spacer()
            
            Text(valueText)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isHovered ? Color(nsColor: .selectedContentBackgroundColor).opacity(0.3) : .clear)
        )
    }
    
    private var valueText: String {
        if showMemory {
            return formatMemory(process.memoryBytes)
        } else {
            let cpu = process.cpuUsage
            if cpu < 1 && cpu > 0 {
                return String(format: "%.1f%%", cpu)
            }
            return String(format: "%.0f%%", cpu)
        }
    }
    
    private var barColor: Color {
        if showMemory {
            let mb = Double(process.memoryBytes) / 1_048_576
            if mb > 1024 { return .red }
            if mb > 500 { return .orange }
            return .green
        } else {
            if process.cpuUsage > 80 { return .red }
            if process.cpuUsage > 40 { return .orange }
            return .green
        }
    }
    
    private func formatMemory(_ bytes: UInt64) -> String {
        let mb = Double(bytes) / 1_048_576
        if mb >= 1024 {
            return String(format: "%.1f GB", mb / 1024)
        }
        return String(format: "%.0f MB", mb)
    }
}

struct TabButton: View {
    let title: String
    let icon: String
    let isSelected: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .medium))
                Text(title)
                    .font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(isSelected ? .primary : .secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(isSelected ? Color(nsColor: .controlBackgroundColor) : .clear)
            )
        }
        .buttonStyle(.plain)
    }
}

struct FooterButton: View {
    let title: String
    let icon: String
    var isDestructive: Bool = false
    let action: () -> Void
    
    @State private var isHovered = false
    
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
                Text(title)
                    .font(.system(size: 12, weight: .medium))
            }
            .foregroundStyle(isDestructive && isHovered ? .red : .primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color(nsColor: .separatorColor).opacity(0.5), lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

struct ErrorBanner: View {
    let message: String
    
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12))
                .foregroundStyle(.orange)
            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.orange.opacity(0.1))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.orange.opacity(0.3), lineWidth: 0.5)
        )
    }
}

struct AlertCardView: View {
    let report: AnomalyReport
    let analysis: AnalysisResult?
    let isAnalyzing: Bool
    let onDismiss: () -> Void
    let onExecute: () -> Void
    let onKill: (pid_t) -> Void
    
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(severityColor)
                Text(report.reason)
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            
            if isAnalyzing {
                HStack(spacing: 8) {
                    ProgressView()
                        .scaleEffect(0.6)
                    Text("Analyzing with AI...")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            } else if let analysis = analysis {
                Text(analysis.explanation)
                    .font(.system(size: 11))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                
                if let target = analysis.targetProcessName {
                    HStack {
                        Label(target, systemImage: "app.fill")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                        
                        Spacer()
                        
                        if analysis.recommendation == .kill || analysis.recommendation == .throttle {
                            Button(action: onExecute) {
                                Text(analysis.recommendation == .kill ? "Kill Process" : "Throttle")
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(analysis.recommendation == .kill ? .red : .orange)
                            .controlSize(.small)
                        }
                    }
                }
            } else if let topProcess = report.topOffenders.first {
                HStack {
                    Label("\(topProcess.name) (\(Int(topProcess.cpuUsage))%)", systemImage: "app.fill")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Kill") { onKill(topProcess.pid) }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                        .controlSize(.small)
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(severityColor.opacity(0.1))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(severityColor.opacity(0.3), lineWidth: 0.5)
        )
    }
    
    private var severityColor: Color {
        switch report.severity {
        case .critical: return .red
        case .high: return .orange
        case .medium: return .yellow
        case .low: return .blue
        }
    }
}

struct StatusPill: View {
    let status: HealthStatus
    
    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(statusColor)
                .frame(width: 6, height: 6)
            Text(statusText)
                .font(.system(size: 9, weight: .semibold))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(
            Capsule()
                .fill(statusColor.opacity(0.15))
        )
    }
    
    private var statusColor: Color {
        switch status {
        case .critical: return .red
        case .warning: return .orange
        case .healthy: return .green
        }
    }
    
    private var statusText: String {
        switch status {
        case .critical: return "Critical"
        case .warning: return "Warning"
        case .healthy: return "Healthy"
        }
    }
}

struct ReportView: View {
    let analysis: DetailedAnalysis
    @Environment(\.dismiss) private var dismiss
    @State private var selectedTab = 0
    
    var body: some View {
        VStack(spacing: 0) {
            headerView
            
            Picker("", selection: $selectedTab) {
                Text("Summary").tag(0)
                Text("Details").tag(1)
                Text("Actions").tag(2)
            }
            .pickerStyle(.segmented)
            .padding()
            
            ScrollView {
                switch selectedTab {
                case 0: summaryTab
                case 1: detailsTab
                case 2: actionsTab
                default: summaryTab
                }
            }
        }
        .frame(width: 500, height: 600)
        .background(Color(nsColor: .windowBackgroundColor))
    }
    
    private var headerView: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("System Analysis Report")
                    .font(.system(size: 16, weight: .semibold))
                Text(analysis.timestamp, style: .date)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            StatusPill(status: analysis.overallStatus)
            Button(action: { dismiss() }) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding()
        .background(Color(nsColor: .controlBackgroundColor))
    }
    
    private var summaryTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(analysis.explanation)
                .font(.system(size: 13))
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color(nsColor: .controlBackgroundColor))
                )
            
            ResourceSection(title: "Memory", icon: "memorychip", analysis: analysis.memoryAnalysis)
            ResourceSection(title: "CPU", icon: "cpu", analysis: analysis.cpuAnalysis)
            
            if !analysis.anomalies.isEmpty {
                AnomaliesSection(anomalies: analysis.anomalies)
            }
        }
        .padding()
    }
    
    private var detailsTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Top Memory Consumers")
                .font(.system(size: 13, weight: .semibold))
            
            ForEach(analysis.topConsumers) { consumer in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(consumer.name)
                            .font(.system(size: 12, weight: .medium))
                        if let note = consumer.note {
                            Text(note)
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Text(consumer.memory)
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color(nsColor: .controlBackgroundColor))
                )
            }
        }
        .padding()
    }
    
    private var actionsTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Recommended Actions")
                .font(.system(size: 13, weight: .semibold))
            
            ForEach(analysis.recommendations) { rec in
                HStack(alignment: .top, spacing: 12) {
                    Text("\(rec.priority)")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(Color.purple))
                    
                    Text(rec.action)
                        .font(.system(size: 12))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color(nsColor: .controlBackgroundColor))
                )
            }
        }
        .padding()
    }
}

struct ResourceSection: View {
    let title: String
    let icon: String
    let analysis: ResourceAnalysis
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: icon)
                    .font(.system(size: 12))
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                StatusPill(status: analysis.status)
            }
            
            Text(analysis.summary)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            
            if !analysis.concerns.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(analysis.concerns, id: \.self) { concern in
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "exclamationmark.circle.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(statusColor)
                            Text(concern)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
    }
    
    private var statusColor: Color {
        switch analysis.status {
        case .critical: return .red
        case .warning: return .orange
        case .healthy: return .green
        }
    }
}

struct AnomaliesSection: View {
    let anomalies: [AnomalyInfo]
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Detected Anomalies")
                .font(.system(size: 13, weight: .semibold))
            
            ForEach(anomalies) { anomaly in
                HStack(alignment: .top, spacing: 8) {
                    Circle()
                        .fill(severityColor(anomaly.severity))
                        .frame(width: 8, height: 8)
                        .padding(.top, 4)
                    
                    VStack(alignment: .leading, spacing: 2) {
                        Text(anomaly.severity.uppercased())
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(severityColor(anomaly.severity))
                        Text(anomaly.description)
                            .font(.system(size: 11))
                            .foregroundStyle(.primary)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(severityColor(anomaly.severity).opacity(0.1))
                )
            }
        }
    }
    
    private func severityColor(_ severity: String) -> Color {
        switch severity.lowercased() {
        case "critical": return .red
        case "high": return .orange
        case "moderate": return .yellow
        default: return .blue
        }
    }
}

struct SettingsView: View {
    @ObservedObject var viewModel: MacMindViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var apiKeyInput: String = ""
    @State private var isKeyVisible: Bool = false
    @State private var showingAuditTrail: Bool = false
    
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Settings")
                    .font(.system(size: 16, weight: .semibold))
                Spacer()
                Button(action: { dismiss() }) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding()
            .background(Color(nsColor: .controlBackgroundColor))
            
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Image(systemName: "key.fill")
                                .foregroundStyle(.purple)
                            Text("Gemini API Key")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        
                        Text("Get your free API key from Google AI Studio")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        
                        HStack(spacing: 8) {
                            if isKeyVisible {
                                TextField("Enter API key...", text: $apiKeyInput)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 12, design: .monospaced))
                            } else {
                                SecureField("Enter API key...", text: $apiKeyInput)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 12))
                            }
                            
                            Button(action: { isKeyVisible.toggle() }) {
                                Image(systemName: isKeyVisible ? "eye.slash" : "eye")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        
                        HStack(spacing: 12) {
                            Button("Save") {
                                viewModel.apiKey = apiKeyInput
                                dismiss()
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.purple)
                            .disabled(apiKeyInput.isEmpty)
                            
                            if viewModel.hasAPIKey {
                                HStack(spacing: 4) {
                                    Circle()
                                        .fill(viewModel.aiConnected ? Color.green : Color.orange)
                                        .frame(width: 6, height: 6)
                                    Text(viewModel.aiConnected ? "Connected" : "Not connected")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            
                            Spacer()
                            
                            Link(destination: URL(string: "https://aistudio.google.com/apikey")!) {
                                HStack(spacing: 4) {
                                    Text("Get API Key")
                                        .font(.system(size: 11, weight: .medium))
                                    Image(systemName: "arrow.up.right")
                                        .font(.system(size: 9))
                                }
                                .foregroundStyle(.purple)
                            }
                        }
                    }
                    .padding()
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Color(nsColor: .controlBackgroundColor))
                    )
                    
                    AutonomyPicker()
                    
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Image(systemName: "doc.text")
                                .foregroundStyle(.blue)
                            Text("Activity Log")
                                .font(.system(size: 13, weight: .semibold))
                            Spacer()
                            Button("View All") {
                                showingAuditTrail = true
                            }
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.blue)
                            .buttonStyle(.plain)
                        }
                        
                        Text("Track all AI analyses and actions taken by MacMind")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .padding()
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Color(nsColor: .controlBackgroundColor))
                    )
                    
                    VStack(alignment: .leading, spacing: 8) {
                        Text("About")
                            .font(.system(size: 13, weight: .semibold))
                        
                        Text("MacMind uses Google's Gemini AI to analyze system performance and provide intelligent recommendations.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        
                        Text("Your API key is stored locally and never shared.")
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                    }
                    .padding()
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Color(nsColor: .controlBackgroundColor))
                    )
                }
                .padding()
            }
        }
        .frame(width: 400, height: 550)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            apiKeyInput = viewModel.apiKey
        }
        .sheet(isPresented: $showingAuditTrail) {
            AuditTrailView()
        }
    }
}
