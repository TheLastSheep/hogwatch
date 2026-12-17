import Foundation
import IOKit

enum SysctlReader {
    static func string(_ name: String) -> String? {
        var size: Int = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else {
            return nil
        }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else {
            return nil
        }
        let value = String(cString: buffer).trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    static func int(_ name: String) -> Int? {
        var value: Int64 = 0
        var size = MemoryLayout<Int64>.size
        if sysctlbyname(name, &value, &size, nil, 0) == 0 {
            if size == MemoryLayout<Int32>.size {
                var int32Val: Int32 = 0
                var int32Size = MemoryLayout<Int32>.size
                if sysctlbyname(name, &int32Val, &int32Size, nil, 0) == 0 {
                    return Int(int32Val)
                }
            }
            return Int(value)
        }
        var int32Val: Int32 = 0
        var int32Size = MemoryLayout<Int32>.size
        if sysctlbyname(name, &int32Val, &int32Size, nil, 0) == 0 {
            return Int(int32Val)
        }
        return nil
    }

    static func uint64(_ name: String) -> UInt64? {
        var value: UInt64 = 0
        var size = MemoryLayout<UInt64>.size
        if sysctlbyname(name, &value, &size, nil, 0) == 0 {
            if size == MemoryLayout<UInt32>.size {
                var val32: UInt32 = 0
                var size32 = MemoryLayout<UInt32>.size
                if sysctlbyname(name, &val32, &size32, nil, 0) == 0 {
                    return UInt64(val32)
                }
            }
            return value
        }
        var val32: UInt32 = 0
        var size32 = MemoryLayout<UInt32>.size
        if sysctlbyname(name, &val32, &size32, nil, 0) == 0 {
            return UInt64(val32)
        }
        return nil
    }

    static func bootTime() -> Date? {
        var tv = timeval()
        var size = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.boottime", &tv, &size, nil, 0) == 0, tv.tv_sec > 0 else {
            return nil
        }
        return Date(timeIntervalSince1970: Double(tv.tv_sec) + Double(tv.tv_usec) / 1_000_000.0)
    }
}

enum IORegistryHelper {
    static func properties(for entry: io_registry_entry_t) -> [String: Any]? {
        var props: Unmanaged<CFMutableDictionary>?
        let kr = IORegistryEntryCreateCFProperties(entry, &props, kCFAllocatorDefault, 0)
        guard kr == KERN_SUCCESS, let dict = props?.takeRetainedValue() as? [String: Any] else {
            return nil
        }
        return dict
    }

    static func properties(atPath path: String) -> [String: Any]? {
        let entry = IORegistryEntryFromPath(kIOMainPortDefault, path)
        guard entry != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(entry) }
        return properties(for: entry)
    }

    static func matchingServices(className: String, body: (io_service_t) -> Void) {
        guard let matching = IOServiceMatching(className) else { return }
        var iterator: io_iterator_t = IO_OBJECT_NULL
        let kr = IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator)
        guard kr == KERN_SUCCESS, iterator != IO_OBJECT_NULL else { return }
        defer { IOObjectRelease(iterator) }

        while true {
            let service = IOIteratorNext(iterator)
            if service == IO_OBJECT_NULL { break }
            defer { IOObjectRelease(service) }
            body(service)
        }
    }

    static func stringValue(_ value: Any?) -> String? {
        if let str = value as? String {
            let trimmed = str.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.controlCharacters))
            return trimmed.isEmpty ? nil : trimmed
        }
        if let data = value as? Data {
            let cleaned = data.prefix { $0 != 0 }
            if let decoded = String(data: cleaned, encoding: .utf8) {
                let trimmed = decoded.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.isEmpty ? nil : trimmed
            }
        }
        return nil
    }

    static func intValue(_ value: Any?) -> Int? {
        if let num = value as? NSNumber {
            return Int(truncatingIfNeeded: num.int64Value)
        }
        if let data = value as? Data, data.count >= 4 {
            if data.count == 8 {
                let v = data.withUnsafeBytes { $0.loadUnaligned(as: Int64.self) }
                return Int(truncatingIfNeeded: Int64(littleEndian: v))
            }
            let v = data.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
            return Int(Int32(littleEndian: v))
        }
        return nil
    }

    static func int64Value(_ value: Any?) -> Int64? {
        if let num = value as? NSNumber {
            return num.int64Value
        }
        return nil
    }

    static func uint64Value(_ value: Any?) -> UInt64? {
        if let num = value as? NSNumber {
            return num.uint64Value
        }
        return nil
    }

    static func doubleValue(_ value: Any?) -> Double? {
        if let num = value as? NSNumber {
            let d = num.doubleValue
            return d.isFinite ? d : nil
        }
        return nil
    }

    static func boolValue(_ value: Any?) -> Bool? {
        if let boolVal = value as? Bool {
            return boolVal
        }
        if let num = value as? NSNumber {
            return num.boolValue
        }
        return nil
    }
}
