import Darwin

/// Hestia's memory footprint, the figure iPadOS's memory limit counts, for the
/// log (`PresenceSummary`): the wall iPad has 2 GB.
enum MemoryFootprint {
    static func megabytes() -> Double? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        return Double(info.phys_footprint) / 1_048_576
    }

    static func describe() -> String {
        megabytes().map { "\(Int($0.rounded())) MB" } ?? "unknown"
    }
}
