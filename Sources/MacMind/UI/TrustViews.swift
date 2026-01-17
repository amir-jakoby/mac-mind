import SwiftUI

struct ConfidenceIndicator: View {
    let confidence: Double
    let showLabel: Bool
    
    init(confidence: Double, showLabel: Bool = true) {
        self.confidence = confidence
        self.showLabel = showLabel
    }
    
    private var level: ConfidenceLevel {
        if confidence >= 0.8 { return .high }
        if confidence >= 0.5 { return .medium }
        return .low
    }
    
    var body: some View {
        HStack(spacing: 4) {
            ZStack {
                Circle()
                    .stroke(level.color.opacity(0.2), lineWidth: 2)
                Circle()
                    .trim(from: 0, to: confidence)
                    .stroke(level.color, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(Int(confidence * 100))")
                    .font(.system(size: 8, weight: .bold, design: .rounded))
                    .foregroundStyle(level.color)
            }
            .frame(width: 24, height: 24)
            
            if showLabel {
                Text(level.label)
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(level.color)
            }
        }
    }
}

struct ReasoningChainView: View {
    let steps: [ReasoningStep]
    @State private var expandedStep: UUID?
    
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                ReasoningStepRow(
                    step: step,
                    isLast: index == steps.count - 1,
                    isExpanded: expandedStep == step.id,
                    onTap: {
                        withAnimation(.spring(response: 0.3)) {
                            expandedStep = expandedStep == step.id ? nil : step.id
                        }
                    }
                )
            }
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
    }
}

struct ReasoningStepRow: View {
    let step: ReasoningStep
    let isLast: Bool
    let isExpanded: Bool
    let onTap: () -> Void
    
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                ZStack {
                    Circle()
                        .fill(step.confidenceLevel.color)
                        .frame(width: 24, height: 24)
                    Text("\(step.step)")
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                }
                
                if !isLast {
                    Rectangle()
                        .fill(Color(nsColor: .separatorColor))
                        .frame(width: 2)
                        .frame(maxHeight: .infinity)
                }
            }
            
            VStack(alignment: .leading, spacing: 4) {
                Button(action: onTap) {
                    HStack {
                        Text(step.title)
                            .font(.system(size: 12, weight: .semibold))
                        Spacer()
                        ConfidenceIndicator(confidence: step.confidence, showLabel: false)
                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }
                .buttonStyle(.plain)
                
                Text(step.description)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                
                if isExpanded && !step.data.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(step.data.keys.sorted()), id: \.self) { key in
                            HStack(spacing: 6) {
                                Text(key)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(.tertiary)
                                Text(step.data[key] ?? "")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .padding(8)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(Color(nsColor: .textBackgroundColor).opacity(0.5))
                    )
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .padding(.bottom, isLast ? 0 : 16)
        }
    }
}

struct AuditTrailView: View {
    @ObservedObject var manager = AuditTrailManager.shared
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Activity Log")
                    .font(.system(size: 16, weight: .semibold))
                Spacer()
                Button("Clear All") {
                    manager.clearAll()
                }
                .font(.system(size: 11))
                .foregroundStyle(.red)
                .buttonStyle(.plain)
                Button(action: { dismiss() }) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding()
            .background(Color(nsColor: .controlBackgroundColor))
            
            if manager.entries.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 40))
                        .foregroundStyle(.tertiary)
                    Text("No activity yet")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(manager.entries) { entry in
                        AuditEntryRow(entry: entry)
                    }
                }
                .listStyle(.inset)
            }
        }
        .frame(width: 450, height: 500)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

struct AuditEntryRow: View {
    let entry: AuditEntry
    
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: iconName)
                .font(.system(size: 14))
                .foregroundStyle(iconColor)
                .frame(width: 24)
            
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(entry.action.rawValue)
                        .font(.system(size: 12, weight: .semibold))
                    Spacer()
                    Text(entry.timestamp, style: .relative)
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
                
                Text(entry.details)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                
                HStack(spacing: 8) {
                    Label(entry.outcome.rawValue, systemImage: outcomeIcon)
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(outcomeColor)
                    
                    Label(entry.triggeredBy.rawValue, systemImage: "person.circle")
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(.vertical, 4)
    }
    
    private var iconName: String {
        switch entry.action {
        case .analyzed: return "magnifyingglass"
        case .suggested: return "lightbulb"
        case .executed: return "bolt"
        case .dismissed: return "xmark.circle"
        case .failed: return "exclamationmark.triangle"
        }
    }
    
    private var iconColor: Color {
        switch entry.outcome {
        case .success: return .green
        case .failed: return .red
        case .pending: return .orange
        case .cancelled: return .gray
        }
    }
    
    private var outcomeIcon: String {
        switch entry.outcome {
        case .success: return "checkmark.circle"
        case .failed: return "xmark.circle"
        case .pending: return "clock"
        case .cancelled: return "minus.circle"
        }
    }
    
    private var outcomeColor: Color {
        switch entry.outcome {
        case .success: return .green
        case .failed: return .red
        case .pending: return .orange
        case .cancelled: return .gray
        }
    }
}

struct AutonomyPicker: View {
    @ObservedObject var manager = AuditTrailManager.shared
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "gauge.with.needle")
                    .font(.system(size: 12))
                    .foregroundStyle(.purple)
                Text("Autonomy Level")
                    .font(.system(size: 13, weight: .semibold))
            }
            
            VStack(spacing: 8) {
                ForEach(AutonomyLevel.allCases, id: \.rawValue) { level in
                    AutonomyOption(
                        level: level,
                        isSelected: manager.autonomyLevel == level,
                        onSelect: { manager.autonomyLevel = level }
                    )
                }
            }
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
    }
}

struct AutonomyOption: View {
    let level: AutonomyLevel
    let isSelected: Bool
    let onSelect: () -> Void
    
    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 12) {
                Image(systemName: level.icon)
                    .font(.system(size: 14))
                    .foregroundStyle(isSelected ? .purple : .secondary)
                    .frame(width: 24)
                
                VStack(alignment: .leading, spacing: 2) {
                    Text(level.title)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                    Text(level.description)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                
                Spacer()
                
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(.purple)
                }
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(isSelected ? Color.purple.opacity(0.1) : .clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(isSelected ? Color.purple.opacity(0.3) : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}
