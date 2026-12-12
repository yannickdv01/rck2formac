import Foundation

public struct ProjectMetadata: Codable, Equatable, Sendable {
    public var name: String
    public var author: String
    public var notes: String
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        name: String,
        author: String = "",
        notes: String = "",
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.name = name
        self.author = author
        self.notes = notes
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct MotorcycleProfile: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var displayName: String
    public var model: String
    public var vinSuffix: String
    public var notes: String
    public var capabilities: Set<Capability>

    public init(
        id: UUID = UUID(),
        displayName: String,
        model: String,
        vinSuffix: String,
        notes: String = "",
        capabilities: Set<Capability>
    ) {
        self.id = id
        self.displayName = displayName
        self.model = model
        self.vinSuffix = vinSuffix
        self.notes = notes
        self.capabilities = capabilities
    }
}

public enum Capability: String, Codable, CaseIterable, Sendable {
    case tractionControl = "Traction control"
    case dynamicDamping = "Dynamic damping"
    case shiftAssistant = "Shift assistant"
    case launchControl = "Launch control"
    case raceABS = "Race ABS"
}

public enum RideMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case rain = "Rain"
    case sport = "Sport"
    case race = "Race"
    case slick = "Slick"

    public var id: String { rawValue }
}

public struct CalibrationLimits: Codable, Equatable, Sendable {
    public var minimum: Double
    public var maximum: Double
    public var step: Double
    public var unit: String

    public init(minimum: Double, maximum: Double, step: Double, unit: String) {
        self.minimum = minimum
        self.maximum = maximum
        self.step = step
        self.unit = unit
    }
}

public struct CalibrationMap: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var xAxisName: String
    public var xAxisUnit: String
    public var xAxis: [Double]
    public var yAxisName: String
    public var yAxisUnit: String
    public var yAxis: [Double]
    public var values: [Double]
    public var limits: CalibrationLimits
    public var isEnabled: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        xAxisName: String,
        xAxisUnit: String,
        xAxis: [Double],
        yAxisName: String,
        yAxisUnit: String,
        yAxis: [Double],
        values: [Double],
        limits: CalibrationLimits,
        isEnabled: Bool = true
    ) {
        precondition(values.count == xAxis.count * yAxis.count)
        self.id = id
        self.name = name
        self.xAxisName = xAxisName
        self.xAxisUnit = xAxisUnit
        self.xAxis = xAxis
        self.yAxisName = yAxisName
        self.yAxisUnit = yAxisUnit
        self.yAxis = yAxis
        self.values = values
        self.limits = limits
        self.isEnabled = isEnabled
    }

    public func index(x: Int, y: Int) -> Int { y * xAxis.count + x }

    public subscript(x: Int, y: Int) -> Double {
        get { values[index(x: x, y: y)] }
        set { values[index(x: x, y: y)] = newValue }
    }

    public var valueRange: ClosedRange<Double> {
        let lower = values.min() ?? limits.minimum
        let upper = values.max() ?? limits.maximum
        return lower...max(lower, upper)
    }

    public func validationIssues() -> [ValidationIssue] {
        var issues: [ValidationIssue] = []
        if values.count != xAxis.count * yAxis.count {
            issues.append(.error("Map dimensions do not match its value count."))
        }
        if !Self.isStrictlyIncreasing(xAxis) || !Self.isStrictlyIncreasing(yAxis) {
            issues.append(.error("Map axes must increase from left to right and top to bottom."))
        }
        for (offset, value) in values.enumerated() where value < limits.minimum || value > limits.maximum {
            issues.append(.error("Cell \(offset + 1) is outside \(limits.minimum)…\(limits.maximum) \(limits.unit)."))
        }
        if limits.step > 0 {
            let tolerance = max(0.000_001, limits.step / 10_000)
            for (offset, value) in values.enumerated() {
                let steps = (value - limits.minimum) / limits.step
                if abs(steps.rounded() - steps) > tolerance {
                    issues.append(.warning("Cell \(offset + 1) does not align with the \(limits.step) step size."))
                }
            }
        }
        let warningJump = (limits.maximum - limits.minimum) * 0.35
        if warningJump > 0 {
            for y in yAxis.indices {
                for x in xAxis.indices {
                    let current = self[x, y]
                    if x > 0, abs(current - self[x - 1, y]) > warningJump {
                        issues.append(.warning("A sharp horizontal transition was detected near row \(y + 1), column \(x + 1)."))
                    }
                    if y > 0, abs(current - self[x, y - 1]) > warningJump {
                        issues.append(.warning("A sharp vertical transition was detected near row \(y + 1), column \(x + 1)."))
                    }
                }
            }
        }
        return Array(issues.prefix(12))
    }

    private static func isStrictlyIncreasing(_ values: [Double]) -> Bool {
        zip(values, values.dropFirst()).allSatisfy(<)
    }
}

public enum ValidationSeverity: String, Codable, Sendable {
    case warning
    case error
}

public struct ValidationIssue: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var severity: ValidationSeverity
    public var message: String

    public init(id: UUID = UUID(), severity: ValidationSeverity, message: String) {
        self.id = id
        self.severity = severity
        self.message = message
    }

    public static func warning(_ message: String) -> Self { .init(severity: .warning, message: message) }
    public static func error(_ message: String) -> Self { .init(severity: .error, message: message) }
}

public struct InjectionCalibration: Codable, Equatable, Sendable {
    public var lambdaControlDisabled: Bool
    public var overrunFuelCutoffDisabled: Bool
    public var engineBrakeLevel: Int
    public var mixtureCorrection: CalibrationMap
}

public struct IgnitionCalibration: Codable, Equatable, Sendable {
    public var knockControlDisabled: Bool
    public var timingOffset: CalibrationMap
}

public struct TractionCalibration: Codable, Equatable, Sendable {
    public var frontTyreRadiusMM: Double
    public var rearTyreRadiusMM: Double
    public var gripByMode: [RideMode: Double]
    public var leanAngleCutoff: CalibrationMap
    public var slipCorrection: CalibrationMap
}

public struct LaunchShiftCalibration: Codable, Equatable, Sendable {
    public var launchRPM: Int
    public var launchSpeedThresholdKPH: Int
    public var shiftTorqueBuildFactor: Double
    public var pitLaneLimiterRPM: Int			
}

public enum DampingBase: String, Codable, CaseIterable, Identifiable, Sendable {
    case dynamic = "Dynamic"
    case track = "Track"
    public var id: String { rawValue }
}

public struct DampingCalibration: Codable, Equatable, Sendable {
    public var baseByMode: [RideMode: DampingBase]
    public var frontFactorPercent: Double
    public var rearCompressionPercent: Double
    public var rearReboundPercent: Double
    public var trackLengthMeters: Int
    public var sectionDamping: CalibrationMap
}

public enum ABSPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case sport = "Standard Sport"
    case race = "Standard Race"
    case slick = "Standard Slick"
    case slickIDM = "Slick IDM"
    public var id: String { rawValue }
}

public struct ABSCalibration: Codable, Equatable, Sendable {
    public var presetByMode: [RideMode: ABSPreset]
}

public struct CalibrationProject: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var metadata: ProjectMetadata
    public var motorcycle: MotorcycleProfile
    public var injection: InjectionCalibration
    public var ignition: IgnitionCalibration
    public var traction: TractionCalibration
    public var launchShift: LaunchShiftCalibration
    public var damping: DampingCalibration
    public var abs: ABSCalibration

    public init(
        schemaVersion: Int = 1,
        metadata: ProjectMetadata,
        motorcycle: MotorcycleProfile,
        injection: InjectionCalibration,
        ignition: IgnitionCalibration,
        traction: TractionCalibration,
        launchShift: LaunchShiftCalibration,
        damping: DampingCalibration,
        abs: ABSCalibration
    ) {
        self.schemaVersion = schemaVersion
        self.metadata = metadata
        self.motorcycle = motorcycle
        self.injection = injection
        self.ignition = ignition
        self.traction = traction
        self.launchShift = launchShift
        self.damping = damping
        self.abs = abs
    }

    public var validationIssues: [ValidationIssue] {
        injection.mixtureCorrection.validationIssues()
            + ignition.timingOffset.validationIssues()
            + traction.leanAngleCutoff.validationIssues()
            + traction.slipCorrection.validationIssues()
            + damping.sectionDamping.validationIssues()
    }
}
