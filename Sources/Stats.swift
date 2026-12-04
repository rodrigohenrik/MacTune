import Foundation
import Darwin

struct SystemStats {
    var ramUsedGB = 0.0
    var ramTotalGB = 0.0
    var ramPercent = 0.0
    var swapUsedGB = 0.0
    var diskFreeGB = 0.0
    var diskTotalGB = 0.0
    var freeGB = 0.0          // free pages
    var availGB = 0.0         // free + inactive (reclaimable)
    var freePct = 100.0       // % free according to the kernel (kern.memorystatus_level)
    var pressureLevel = 1     // 1 normal, 2 warning, 4 critical
}

enum Stats {
    static func read() -> SystemStats {
        var s = SystemStats()
        let total = Double(ProcessInfo.processInfo.physicalMemory)
        s.ramTotalGB = total / 1_073_741_824

        var vm = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let kr = withUnsafeMutablePointer(to: &vm) { ptr -> kern_return_t in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        if kr == KERN_SUCCESS {
            let page = Double(getpagesize())
            let used = (Double(vm.active_count) + Double(vm.wire_count) + Double(vm.compressor_page_count)) * page
            s.ramUsedGB = used / 1_073_741_824
            s.ramPercent = min(100, used / total * 100)
            s.freeGB = Double(vm.free_count) * page / 1_073_741_824
            s.availGB = (Double(vm.free_count) + Double(vm.inactive_count)) * page / 1_073_741_824
        }

        var lvl: Int32 = 0
        var lsz = MemoryLayout<Int32>.size
        if sysctlbyname("kern.memorystatus_level", &lvl, &lsz, nil, 0) == 0 { s.freePct = Double(lvl) }
        var pl: Int32 = 1
        lsz = MemoryLayout<Int32>.size
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &pl, &lsz, nil, 0) == 0 { s.pressureLevel = Int(pl) }

        var sw = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &sw, &size, nil, 0) == 0 {
            s.swapUsedGB = Double(sw.xsu_used) / 1_073_741_824
        }

        let home = FileManager.default.homeDirectoryForCurrentUser
        if let v = try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]) {
            s.diskFreeGB = Double(v.volumeAvailableCapacityForImportantUsage ?? 0) / 1_000_000_000
            s.diskTotalGB = Double(v.volumeTotalCapacity ?? 0) / 1_000_000_000
        }
        return s
    }
}

extension SystemStats {
    var pressureText: String {
        switch pressureLevel { case 4: return L("critical"); case 2: return L("high"); default: return "normal" }
    }
}

enum Fmt {
    static func bytes(_ b: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: b, countStyle: .file)
    }
}
