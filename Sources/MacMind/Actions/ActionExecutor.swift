import Foundation
import Darwin

protocol ActionExecuting: Sendable {
    func killProcess(pid: pid_t) async throws
    func forceKillProcess(pid: pid_t) async throws
    func throttleProcess(pid: pid_t) async throws
}

final class ActionExecutor: ActionExecuting, @unchecked Sendable {
    
    enum ActionError: Error {
        case processNotFound
        case permissionDenied
        case protectedProcess
        case killFailed(String)
    }
    
    private let protectedProcesses: Set<String> = [
        "kernel_task",
        "launchd",
        "WindowServer",
        "loginwindow",
        "SystemUIServer",
        "Finder",
        "Dock"
    ]
    
    private let minProtectedPID: pid_t = 100
    
    func killProcess(pid: pid_t) async throws {
        try validateProcess(pid: pid)
        
        let result = Darwin.kill(pid, SIGTERM)
        
        if result != 0 {
            let errorCode = errno
            switch errorCode {
            case ESRCH:
                throw ActionError.processNotFound
            case EPERM:
                throw ActionError.permissionDenied
            default:
                throw ActionError.killFailed("errno: \(errorCode)")
            }
        }
        
        try await Task.sleep(for: .seconds(2))
        
        let checkResult = Darwin.kill(pid, 0)
        if checkResult == 0 {
            try await forceKillProcess(pid: pid)
        }
    }
    
    func forceKillProcess(pid: pid_t) async throws {
        try validateProcess(pid: pid)
        
        let result = Darwin.kill(pid, SIGKILL)
        
        if result != 0 {
            let errorCode = errno
            switch errorCode {
            case ESRCH:
                return
            case EPERM:
                throw ActionError.permissionDenied
            default:
                throw ActionError.killFailed("errno: \(errorCode)")
            }
        }
    }
    
    func throttleProcess(pid: pid_t) async throws {
        try validateProcess(pid: pid)
        
        let result = Darwin.kill(pid, SIGSTOP)
        
        if result != 0 {
            let errorCode = errno
            switch errorCode {
            case ESRCH:
                throw ActionError.processNotFound
            case EPERM:
                throw ActionError.permissionDenied
            default:
                throw ActionError.killFailed("errno: \(errorCode)")
            }
        }
    }
    
    private func validateProcess(pid: pid_t) throws {
        guard pid > minProtectedPID else {
            throw ActionError.protectedProcess
        }
        
        var pathBuffer = [CChar](repeating: 0, count: 4096)
        proc_pidpath(pid, &pathBuffer, UInt32(pathBuffer.count))
        let path = String(cString: pathBuffer)
        let name = (path as NSString).lastPathComponent
        
        if protectedProcesses.contains(name) {
            throw ActionError.protectedProcess
        }
    }
}
