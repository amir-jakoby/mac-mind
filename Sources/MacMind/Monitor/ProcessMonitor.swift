import Foundation
import Darwin

protocol ProcessMonitoring: Sendable {
    func getSnapshot() async throws -> SystemSnapshot
}

actor ProcessMonitor: ProcessMonitoring {
    
    private var previousCPUInfo: host_cpu_load_info?
    private var previousProcessCPU: [pid_t: (user: UInt64, system: UInt64, timestamp: Date)] = [:]
    
    enum MonitorError: Error {
        case failedToGetProcessList
        case failedToGetProcessInfo(pid: pid_t)
        case failedToGetSystemCPU
        case failedToGetSystemMemory
    }
    
    func getSnapshot() async throws -> SystemSnapshot {
        let processes = try getAllProcesses()
        let cpu = try getSystemCPU()
        let memory = try getDetailedMemory()
        let loadAvg = getLoadAverages()
        
        return SystemSnapshot(
            timestamp: Date(),
            systemCPU: cpu,
            memory: memory,
            loadAverages: loadAvg,
            processes: processes
        )
    }
    
    private func getAllProcesses() throws -> [AppProcess] {
        var pids = [pid_t](repeating: 0, count: 2048)
        let bytesReturned = proc_listallpids(&pids, Int32(MemoryLayout<pid_t>.size * pids.count))
        
        guard bytesReturned > 0 else {
            throw MonitorError.failedToGetProcessList
        }
        
        let pidCount = Int(bytesReturned) / MemoryLayout<pid_t>.size
        let totalMemory = UInt64(Foundation.ProcessInfo.processInfo.physicalMemory)
        
        var processes: [AppProcess] = []
        var currentPIDs = Set<pid_t>()
        
        for i in 0..<pidCount {
            let pid = pids[i]
            guard pid > 0 else { continue }
            currentPIDs.insert(pid)
            
            if let info = getProcessInfo(pid: pid, totalMemory: totalMemory) {
                processes.append(info)
            }
        }
        
        pruneStaleProcesses(currentPIDs: currentPIDs)
        
        return processes
    }
    
    private func pruneStaleProcesses(currentPIDs: Set<pid_t>) {
        let stalePIDs = Set(previousProcessCPU.keys).subtracting(currentPIDs)
        for pid in stalePIDs {
            previousProcessCPU.removeValue(forKey: pid)
        }
    }
    
    private func getProcessInfo(pid: pid_t, totalMemory: UInt64) -> AppProcess? {
        var taskInfo = proc_taskinfo()
        let taskInfoSize = Int32(MemoryLayout<proc_taskinfo>.size)
        
        let result = proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &taskInfo, taskInfoSize)
        guard result == taskInfoSize else { return nil }
        
        var pathBuffer = [CChar](repeating: 0, count: 4096)
        proc_pidpath(pid, &pathBuffer, UInt32(pathBuffer.count))
        let path = String(cString: pathBuffer)
        let name = (path as NSString).lastPathComponent
        
        guard !name.isEmpty else { return nil }
        
        let memoryBytes = UInt64(taskInfo.pti_resident_size)
        let memoryPercent = totalMemory > 0 ? Double(memoryBytes) / Double(totalMemory) * 100.0 : 0.0
        
        let cpuUsage = calculateProcessCPU(pid: pid, taskInfo: taskInfo)
        let startTime = getProcessStartTime(pid: pid)
        
        return AppProcess(
            pid: pid,
            name: name,
            cpuUsage: cpuUsage,
            memoryBytes: memoryBytes,
            memoryPercent: memoryPercent,
            startTime: startTime
        )
    }
    
    private func getProcessStartTime(pid: pid_t) -> Date? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        let result = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size)
        guard result == size else { return nil }
        
        let seconds = TimeInterval(info.pbi_start_tvsec)
        let microseconds = TimeInterval(info.pbi_start_tvusec) / 1_000_000
        return Date(timeIntervalSince1970: seconds + microseconds)
    }
    
    private func calculateProcessCPU(pid: pid_t, taskInfo: proc_taskinfo) -> Double {
        let currentUser = taskInfo.pti_total_user
        let currentSystem = taskInfo.pti_total_system
        let now = Date()
        
        guard let previous = previousProcessCPU[pid] else {
            previousProcessCPU[pid] = (user: currentUser, system: currentSystem, timestamp: now)
            return 0.0
        }
        
        let elapsed = now.timeIntervalSince(previous.timestamp)
        guard elapsed > 0 else { return 0.0 }
        
        let userDelta = currentUser > previous.user ? currentUser - previous.user : 0
        let systemDelta = currentSystem > previous.system ? currentSystem - previous.system : 0
        let totalDelta = userDelta + systemDelta
        
        previousProcessCPU[pid] = (user: currentUser, system: currentSystem, timestamp: now)
        
        let cpuTime = Double(totalDelta) / 1_000_000_000.0
        let cpuPercent = (cpuTime / elapsed) * 100.0
        
        return min(cpuPercent, 800.0)
    }
    
    private func getSystemCPU() throws -> Double {
        var cpuLoadInfo = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        
        let result = withUnsafeMutablePointer(to: &cpuLoadInfo) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, intPtr, &count)
            }
        }
        
        guard result == KERN_SUCCESS else {
            throw MonitorError.failedToGetSystemCPU
        }
        
        guard let previous = previousCPUInfo else {
            previousCPUInfo = cpuLoadInfo
            return 0.0
        }
        
        let userDelta = cpuLoadInfo.cpu_ticks.0 - previous.cpu_ticks.0
        let systemDelta = cpuLoadInfo.cpu_ticks.1 - previous.cpu_ticks.1
        let idleDelta = cpuLoadInfo.cpu_ticks.2 - previous.cpu_ticks.2
        let niceDelta = cpuLoadInfo.cpu_ticks.3 - previous.cpu_ticks.3
        
        let totalDelta = userDelta + systemDelta + idleDelta + niceDelta
        
        previousCPUInfo = cpuLoadInfo
        
        guard totalDelta > 0 else { return 0.0 }
        
        let usedDelta = userDelta + systemDelta + niceDelta
        return Double(usedDelta) / Double(totalDelta) * 100.0
    }
    
    private func getDetailedMemory() throws -> MemoryInfo {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        
        let result = withUnsafeMutablePointer(to: &stats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPtr, &count)
            }
        }
        
        guard result == KERN_SUCCESS else {
            throw MonitorError.failedToGetSystemMemory
        }
        
        let pageSize = UInt64(vm_kernel_page_size)
        let total = UInt64(Foundation.ProcessInfo.processInfo.physicalMemory)
        
        let active = UInt64(stats.active_count) * pageSize
        let inactive = UInt64(stats.inactive_count) * pageSize
        let wired = UInt64(stats.wire_count) * pageSize
        let compressed = UInt64(stats.compressor_page_count) * pageSize
        let free = UInt64(stats.free_count) * pageSize
        
        let used = active + wired + compressed
        
        var swapUsage = xsw_usage()
        var swapSize = MemoryLayout<xsw_usage>.size
        let swapResult = sysctlbyname("vm.swapusage", &swapUsage, &swapSize, nil, 0)
        let swapUsed = swapResult == 0 ? UInt64(swapUsage.xsu_used) : 0
        
        return MemoryInfo(
            total: total,
            used: used,
            free: free,
            active: active,
            inactive: inactive,
            wired: wired,
            compressed: compressed,
            swapUsed: swapUsed
        )
    }
    
    private func getLoadAverages() -> LoadAverages {
        var loadavg = [Double](repeating: 0, count: 3)
        getloadavg(&loadavg, 3)
        return LoadAverages(
            oneMinute: loadavg[0],
            fiveMinute: loadavg[1],
            fifteenMinute: loadavg[2]
        )
    }
}
