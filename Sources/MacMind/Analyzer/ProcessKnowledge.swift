import Foundation

enum ProcessCategory: String, Sendable {
    case system
    case apple
    case browser
    case developer
    case productivity
    case media
    case utility
    case background
    case unknown
}

enum SafeAction: String, Sendable {
    case canKill
    case canThrottle
    case restartOnly
    case neverKill
    case askUser
}

struct ProcessMetadata: Sendable {
    let category: ProcessCategory
    let description: String
    let safeAction: SafeAction
    let notes: String?
    let highUsageReason: String?
}

struct ProcessKnowledge: Sendable {
    static let shared = ProcessKnowledge()
    
    private let database: [String: ProcessMetadata] = [
        // System Critical - NEVER kill
        "kernel_task": ProcessMetadata(
            category: .system,
            description: "macOS kernel and thermal management",
            safeAction: .neverKill,
            notes: "High CPU often means thermal throttling - check fans/cooling",
            highUsageReason: "Thermal management active - Mac is hot"
        ),
        "launchd": ProcessMetadata(
            category: .system,
            description: "System and service manager (PID 1)",
            safeAction: .neverKill,
            notes: "Parent of all processes",
            highUsageReason: nil
        ),
        "WindowServer": ProcessMetadata(
            category: .system,
            description: "Display compositor and UI renderer",
            safeAction: .neverKill,
            notes: "Killing logs you out",
            highUsageReason: "Many windows/displays or GPU-heavy apps"
        ),
        "loginwindow": ProcessMetadata(
            category: .system,
            description: "Login and session manager",
            safeAction: .neverKill,
            notes: "Killing logs you out",
            highUsageReason: nil
        ),
        "SystemUIServer": ProcessMetadata(
            category: .system,
            description: "Menu bar and system UI",
            safeAction: .restartOnly,
            notes: "Can restart via Activity Monitor",
            highUsageReason: nil
        ),
        "Finder": ProcessMetadata(
            category: .apple,
            description: "File manager",
            safeAction: .restartOnly,
            notes: "Relaunch from Dock",
            highUsageReason: "Large folder operations or network drives"
        ),
        "Dock": ProcessMetadata(
            category: .apple,
            description: "Application dock and Exposé",
            safeAction: .restartOnly,
            notes: "Auto-restarts if killed",
            highUsageReason: nil
        ),
        
        // Spotlight / Indexing - safe to throttle
        "mds": ProcessMetadata(
            category: .system,
            description: "Metadata server (Spotlight coordinator)",
            safeAction: .canThrottle,
            notes: "Core Spotlight process",
            highUsageReason: "Rebuilding search index"
        ),
        "mds_stores": ProcessMetadata(
            category: .system,
            description: "Spotlight indexing worker",
            safeAction: .canThrottle,
            notes: "High CPU after new files added or OS update",
            highUsageReason: "Indexing new/changed files - temporary"
        ),
        "mdworker": ProcessMetadata(
            category: .system,
            description: "Spotlight index worker",
            safeAction: .canThrottle,
            notes: "Multiple instances normal",
            highUsageReason: "Processing file metadata"
        ),
        "mdworker_shared": ProcessMetadata(
            category: .system,
            description: "Shared Spotlight worker",
            safeAction: .canThrottle,
            notes: nil,
            highUsageReason: "Indexing in progress"
        ),
        
        // Apple Services
        "backupd": ProcessMetadata(
            category: .apple,
            description: "Time Machine backup daemon",
            safeAction: .canThrottle,
            notes: "Let it finish if possible",
            highUsageReason: "Backup in progress"
        ),
        "photolibraryd": ProcessMetadata(
            category: .apple,
            description: "Photos library sync and analysis",
            safeAction: .canThrottle,
            notes: "Face recognition and iCloud sync",
            highUsageReason: "Processing photos or syncing with iCloud"
        ),
        "photoanalysisd": ProcessMetadata(
            category: .apple,
            description: "Photos ML analysis",
            safeAction: .canThrottle,
            notes: "Machine learning on photos",
            highUsageReason: "Analyzing photos for faces/objects"
        ),
        "cloudd": ProcessMetadata(
            category: .apple,
            description: "iCloud sync daemon",
            safeAction: .canThrottle,
            notes: nil,
            highUsageReason: "Syncing iCloud data"
        ),
        "bird": ProcessMetadata(
            category: .apple,
            description: "iCloud Drive sync",
            safeAction: .canThrottle,
            notes: nil,
            highUsageReason: "Uploading/downloading iCloud files"
        ),
        "nsurlsessiond": ProcessMetadata(
            category: .apple,
            description: "Background network transfers",
            safeAction: .canThrottle,
            notes: "Used by many apps for downloads",
            highUsageReason: "Background downloads active"
        ),
        "softwareupdated": ProcessMetadata(
            category: .apple,
            description: "macOS software update",
            safeAction: .canThrottle,
            notes: "May be downloading updates",
            highUsageReason: "Checking or downloading updates"
        ),
        "iconservicesagent": ProcessMetadata(
            category: .apple,
            description: "App icon cache",
            safeAction: .canKill,
            notes: "Rebuilds icon cache",
            highUsageReason: "Rebuilding icon cache after app installs"
        ),
        
        // Browsers
        "Safari": ProcessMetadata(
            category: .browser,
            description: "Apple web browser",
            safeAction: .canKill,
            notes: "Check number of open tabs",
            highUsageReason: "Many tabs or heavy web pages"
        ),
        "com.apple.WebKit.WebContent": ProcessMetadata(
            category: .browser,
            description: "Safari tab renderer",
            safeAction: .canKill,
            notes: "Each tab is separate process",
            highUsageReason: "Heavy web page content"
        ),
        "com.apple.WebKit.Networking": ProcessMetadata(
            category: .browser,
            description: "Safari network handler",
            safeAction: .canKill,
            notes: nil,
            highUsageReason: "Downloading content"
        ),
        "Google Chrome": ProcessMetadata(
            category: .browser,
            description: "Google web browser",
            safeAction: .canKill,
            notes: "Known for high memory use",
            highUsageReason: "Many tabs or extensions"
        ),
        "Google Chrome Helper": ProcessMetadata(
            category: .browser,
            description: "Chrome tab/extension renderer",
            safeAction: .canKill,
            notes: "One per tab/extension",
            highUsageReason: "Heavy web page or extension"
        ),
        "Firefox": ProcessMetadata(
            category: .browser,
            description: "Mozilla web browser",
            safeAction: .canKill,
            notes: nil,
            highUsageReason: "Many tabs open"
        ),
        "Arc": ProcessMetadata(
            category: .browser,
            description: "Arc web browser",
            safeAction: .canKill,
            notes: nil,
            highUsageReason: "Many spaces or tabs"
        ),
        
        // Developer Tools
        "Xcode": ProcessMetadata(
            category: .developer,
            description: "Apple IDE",
            safeAction: .askUser,
            notes: "Save work before killing",
            highUsageReason: "Indexing, building, or running simulator"
        ),
        "SourceKitService": ProcessMetadata(
            category: .developer,
            description: "Swift/Xcode code intelligence",
            safeAction: .canKill,
            notes: "Xcode restarts it automatically",
            highUsageReason: "Indexing Swift code"
        ),
        "swift-frontend": ProcessMetadata(
            category: .developer,
            description: "Swift compiler",
            safeAction: .canKill,
            notes: "Part of build process",
            highUsageReason: "Compiling Swift code"
        ),
        "clang": ProcessMetadata(
            category: .developer,
            description: "C/C++/ObjC compiler",
            safeAction: .canKill,
            notes: "Part of build process",
            highUsageReason: "Compiling code"
        ),
        "lldb": ProcessMetadata(
            category: .developer,
            description: "Debugger",
            safeAction: .canKill,
            notes: "Debugger for Xcode",
            highUsageReason: "Debugging session active"
        ),
        "Simulator": ProcessMetadata(
            category: .developer,
            description: "iOS/watchOS/tvOS Simulator",
            safeAction: .canKill,
            notes: nil,
            highUsageReason: "Running simulated device"
        ),
        "com.apple.CoreSimulator.CoreSimulatorService": ProcessMetadata(
            category: .developer,
            description: "Simulator backend",
            safeAction: .canKill,
            notes: nil,
            highUsageReason: "Managing simulator devices"
        ),
        "node": ProcessMetadata(
            category: .developer,
            description: "Node.js runtime",
            safeAction: .canKill,
            notes: "Check what's running it",
            highUsageReason: "Running JS application or dev server"
        ),
        "ruby": ProcessMetadata(
            category: .developer,
            description: "Ruby runtime",
            safeAction: .canKill,
            notes: "Often used by dev tools",
            highUsageReason: "Running Ruby script"
        ),
        "Python": ProcessMetadata(
            category: .developer,
            description: "Python runtime",
            safeAction: .canKill,
            notes: nil,
            highUsageReason: "Running Python script"
        ),
        "python3": ProcessMetadata(
            category: .developer,
            description: "Python 3 runtime",
            safeAction: .canKill,
            notes: nil,
            highUsageReason: "Running Python script"
        ),
        "docker": ProcessMetadata(
            category: .developer,
            description: "Docker container runtime",
            safeAction: .askUser,
            notes: "May have running containers",
            highUsageReason: "Running containers"
        ),
        "com.docker.hyperkit": ProcessMetadata(
            category: .developer,
            description: "Docker VM",
            safeAction: .askUser,
            notes: "Docker's Linux VM",
            highUsageReason: "Container workloads"
        ),
        "ollama": ProcessMetadata(
            category: .developer,
            description: "Local LLM runtime",
            safeAction: .canKill,
            notes: "MacMind uses this for AI analysis",
            highUsageReason: "Running AI model inference"
        ),
        
        // Productivity
        "Mail": ProcessMetadata(
            category: .productivity,
            description: "Apple Mail",
            safeAction: .canKill,
            notes: nil,
            highUsageReason: "Syncing or searching mail"
        ),
        "Slack": ProcessMetadata(
            category: .productivity,
            description: "Team messaging",
            safeAction: .canKill,
            notes: "Electron app - can be memory heavy",
            highUsageReason: "Many workspaces or calls active"
        ),
        "Slack Helper": ProcessMetadata(
            category: .productivity,
            description: "Slack renderer process",
            safeAction: .canKill,
            notes: nil,
            highUsageReason: nil
        ),
        "zoom.us": ProcessMetadata(
            category: .productivity,
            description: "Zoom video conferencing",
            safeAction: .askUser,
            notes: "Check if in meeting",
            highUsageReason: "Video call active"
        ),
        "Microsoft Word": ProcessMetadata(
            category: .productivity,
            description: "Word processor",
            safeAction: .askUser,
            notes: "Save before killing",
            highUsageReason: "Large document or many open files"
        ),
        "Microsoft Excel": ProcessMetadata(
            category: .productivity,
            description: "Spreadsheet",
            safeAction: .askUser,
            notes: "Save before killing",
            highUsageReason: "Large spreadsheet or calculations"
        ),
        "Microsoft Outlook": ProcessMetadata(
            category: .productivity,
            description: "Email client",
            safeAction: .canKill,
            notes: nil,
            highUsageReason: "Syncing or searching"
        ),
        "Notion": ProcessMetadata(
            category: .productivity,
            description: "Note-taking app",
            safeAction: .canKill,
            notes: "Electron app",
            highUsageReason: "Syncing or large databases"
        ),
        "Linear": ProcessMetadata(
            category: .productivity,
            description: "Issue tracker",
            safeAction: .canKill,
            notes: nil,
            highUsageReason: nil
        ),
        
        // Media
        "Music": ProcessMetadata(
            category: .media,
            description: "Apple Music",
            safeAction: .canKill,
            notes: nil,
            highUsageReason: "Syncing library or playing audio"
        ),
        "Spotify": ProcessMetadata(
            category: .media,
            description: "Music streaming",
            safeAction: .canKill,
            notes: nil,
            highUsageReason: "Streaming or downloading"
        ),
        "VLC": ProcessMetadata(
            category: .media,
            description: "Media player",
            safeAction: .canKill,
            notes: nil,
            highUsageReason: "Playing video"
        ),
        "QuickTime Player": ProcessMetadata(
            category: .media,
            description: "Apple media player",
            safeAction: .canKill,
            notes: "Check for screen recording",
            highUsageReason: "Recording or playing video"
        ),
        "Photos": ProcessMetadata(
            category: .media,
            description: "Apple Photos",
            safeAction: .canKill,
            notes: nil,
            highUsageReason: "Syncing or analyzing photos"
        ),
        
        // Utilities
        "Alfred": ProcessMetadata(
            category: .utility,
            description: "Launcher and automation",
            safeAction: .canKill,
            notes: nil,
            highUsageReason: nil
        ),
        "Raycast": ProcessMetadata(
            category: .utility,
            description: "Launcher and productivity",
            safeAction: .canKill,
            notes: nil,
            highUsageReason: nil
        ),
        "1Password": ProcessMetadata(
            category: .utility,
            description: "Password manager",
            safeAction: .canKill,
            notes: nil,
            highUsageReason: nil
        ),
        "CleanMyMac": ProcessMetadata(
            category: .utility,
            description: "System cleaner",
            safeAction: .canKill,
            notes: nil,
            highUsageReason: "Scanning or cleaning"
        ),
        "Little Snitch": ProcessMetadata(
            category: .utility,
            description: "Network monitor/firewall",
            safeAction: .askUser,
            notes: "Security tool",
            highUsageReason: "Monitoring network traffic"
        ),
        "Bartender": ProcessMetadata(
            category: .utility,
            description: "Menu bar organizer",
            safeAction: .canKill,
            notes: nil,
            highUsageReason: nil
        ),
        
        // Background/Agents
        "accountsd": ProcessMetadata(
            category: .background,
            description: "Account credentials manager",
            safeAction: .neverKill,
            notes: nil,
            highUsageReason: "Syncing account info"
        ),
        "trustd": ProcessMetadata(
            category: .background,
            description: "Certificate trust evaluation",
            safeAction: .neverKill,
            notes: nil,
            highUsageReason: "Verifying certificates"
        ),
        "distnoted": ProcessMetadata(
            category: .background,
            description: "Distributed notifications",
            safeAction: .neverKill,
            notes: nil,
            highUsageReason: nil
        ),
        "cfprefsd": ProcessMetadata(
            category: .background,
            description: "Preferences daemon",
            safeAction: .neverKill,
            notes: nil,
            highUsageReason: nil
        ),
        "coreaudiod": ProcessMetadata(
            category: .background,
            description: "Audio system daemon",
            safeAction: .restartOnly,
            notes: "Restart fixes audio issues",
            highUsageReason: "Audio processing"
        ),
        "bluetoothd": ProcessMetadata(
            category: .background,
            description: "Bluetooth daemon",
            safeAction: .restartOnly,
            notes: nil,
            highUsageReason: "Bluetooth device activity"
        ),
        "airportd": ProcessMetadata(
            category: .background,
            description: "WiFi daemon",
            safeAction: .neverKill,
            notes: nil,
            highUsageReason: nil
        ),
        "coreduetd": ProcessMetadata(
            category: .background,
            description: "Knowledge/usage tracking",
            safeAction: .canThrottle,
            notes: "Siri suggestions",
            highUsageReason: "Processing usage patterns"
        ),
        "suggestd": ProcessMetadata(
            category: .background,
            description: "Siri suggestions",
            safeAction: .canThrottle,
            notes: nil,
            highUsageReason: "Building suggestions"
        ),
        "remindd": ProcessMetadata(
            category: .background,
            description: "Reminders sync",
            safeAction: .canKill,
            notes: nil,
            highUsageReason: "Syncing reminders"
        ),
        "CalendarAgent": ProcessMetadata(
            category: .background,
            description: "Calendar sync",
            safeAction: .canKill,
            notes: nil,
            highUsageReason: "Syncing calendars"
        ),
        "IMDPersistenceAgent": ProcessMetadata(
            category: .background,
            description: "Messages database",
            safeAction: .canThrottle,
            notes: nil,
            highUsageReason: "Processing messages"
        ),
        "CommCenter": ProcessMetadata(
            category: .background,
            description: "Cellular/Phone management",
            safeAction: .neverKill,
            notes: nil,
            highUsageReason: nil
        ),
        "secd": ProcessMetadata(
            category: .background,
            description: "Security/keychain daemon",
            safeAction: .neverKill,
            notes: nil,
            highUsageReason: nil
        ),
        "containermanagerd": ProcessMetadata(
            category: .background,
            description: "App sandbox manager",
            safeAction: .neverKill,
            notes: nil,
            highUsageReason: nil
        ),
        "installd": ProcessMetadata(
            category: .background,
            description: "App installer",
            safeAction: .canThrottle,
            notes: nil,
            highUsageReason: "Installing or updating apps"
        ),
    ]
    
    func lookup(_ processName: String) -> ProcessMetadata? {
        if let direct = database[processName] {
            return direct
        }
        
        for (key, info) in database {
            if processName.lowercased().contains(key.lowercased()) {
                return info
            }
            if key.lowercased().contains(processName.lowercased()) && processName.count > 3 {
                return info
            }
        }
        
        return nil
    }
    
    func isSafeToKill(_ processName: String) -> Bool {
        guard let info = lookup(processName) else { return true }
        return info.safeAction == .canKill
    }
    
    func getRecommendedAction(_ processName: String) -> SafeAction {
        guard let info = lookup(processName) else { return .askUser }
        return info.safeAction
    }
    
    func getDescription(_ processName: String) -> String? {
        return lookup(processName)?.description
    }
    
    func getHighUsageReason(_ processName: String) -> String? {
        return lookup(processName)?.highUsageReason
    }
    
    func enrichProcessList(_ processes: [AppProcess]) -> [(process: AppProcess, info: ProcessMetadata?)] {
        return processes.map { ($0, lookup($0.name)) }
    }
}
