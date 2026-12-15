//
//  BatteryTemperatureSensor.swift
//  Hammerspoon 2
//

import Foundation
import IOKit

/// Reads the battery temperature from the System Management Controller (SMC).
///
/// macOS 27.2 doesn't publish a battery temperature in the IORegistry (#611), and has no public
/// API for it. The SMC interface is undocumented, so every failure here just means "no reading".
nonisolated enum BatteryTemperatureSensor {
    /// The battery's temperature in °C, or `nil` if it can't be read.
    static func read() -> Double? {
        let service = unsafe IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(service) }

        var connection: io_connect_t = IO_OBJECT_NULL
        guard unsafe IOServiceOpen(service, mach_task_self_, 0, &connection) == kIOReturnSuccess else { return nil }
        defer { IOServiceClose(connection) }

        let key = fourCharCode("TB0T")
        guard let info = call(connection, command: .keyInfo, key: key) else { return nil }
        let size = uint32(info, at: Offset.dataSize)
        guard (1...32).contains(size),
              let value = call(connection, command: .readKey, key: key, dataSize: size) else { return nil }

        return decode(type: uint32(info, at: Offset.dataType),
                      bytes: Array(value[Offset.data..<(Offset.data + Int(size))]))
    }

    /// Decodes an SMC temperature: `flt ` (a little-endian float) on Apple Silicon, `sp78`
    /// (big-endian 8.8 fixed point) on Intel. Readings no battery could have return `nil`.
    static func decode(type: UInt32, bytes: [UInt8]) -> Double? {
        let celsius: Double
        if type == fourCharCode("flt "), bytes.count == 4 {
            celsius = Double(Float(bitPattern: uint32(bytes, at: 0)))
        } else if type == fourCharCode("sp78"), bytes.count == 2 {
            celsius = Double(Int16(bitPattern: UInt16(bytes[0]) << 8 | UInt16(bytes[1]))) / 256
        } else {
            return nil
        }
        return (-40.0...150.0).contains(celsius) ? celsius : nil
    }

    static func fourCharCode(_ text: String) -> UInt32 {
        text.utf8.reduce(0) { $0 << 8 | UInt32($1) }
    }

    // MARK: - Kernel interface

    private enum Command: UInt8 {
        case readKey = 5
        case keyInfo = 9
    }

    /// Where the fields we use are in the 80-byte struct AppleSMC takes and returns
    private enum Offset {
        static let key = 0
        static let dataSize = 28
        static let dataType = 32
        static let result = 40
        static let command = 42
        static let data = 48
        static let total = 80
    }

    private static func call(_ connection: io_connect_t, command: Command, key: UInt32,
                             dataSize: UInt32 = 0) -> [UInt8]? {
        var input = [UInt8](repeating: 0, count: Offset.total)
        input.replaceSubrange(Offset.key..<(Offset.key + 4), with: littleEndianBytes(key))
        input.replaceSubrange(Offset.dataSize..<(Offset.dataSize + 4), with: littleEndianBytes(dataSize))
        input[Offset.command] = command.rawValue

        var output = [UInt8](repeating: 0, count: Offset.total)
        var outputSize = Offset.total
        let handleYPCEvent: UInt32 = 2
        guard unsafe IOConnectCallStructMethod(connection, handleYPCEvent, input, input.count,
                                               &output, &outputSize) == kIOReturnSuccess,
              outputSize == Offset.total, output[Offset.result] == 0 else { return nil }
        return output
    }

    private static func littleEndianBytes(_ value: UInt32) -> [UInt8] {
        (0..<4).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }
    }

    private static func uint32(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        (0..<4).reduce(0) { $0 | UInt32(bytes[offset + $1]) << (8 * $1) }
    }
}
