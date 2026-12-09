import Foundation

public extension CalibrationProject {
    static func demo() -> CalibrationProject {
        let rpm = [3_000.0, 5_000.0, 7_000.0, 9_000.0, 11_000.0, 13_000.0]
        let throttle = [0.0, 20.0, 40.0, 60.0, 80.0, 100.0]
        let neutralMap = Array(repeating: 1.0, count: rpm.count * throttle.count)
        let zeroMap = Array(repeating: 0.0, count: rpm.count * throttle.count)
        let rideModes = RideMode.allCases

        let mixture = CalibrationMap(
            name: "Mixture correction factor",
            xAxisName: "Engine speed",
            xAxisUnit: "rpm",
            xAxis: rpm,
            yAxisName: "Throttle",
            yAxisUnit: "%",
            yAxis: throttle,
            values: neutralMap,
            limits: .init(minimum: 0.8, maximum: 1.2, step: 0.01, unit: "×")
        )
        let ignition = CalibrationMap(
            name: "Ignition timing offset",
            xAxisName: "Engine speed",
            xAxisUnit: "rpm",
            xAxis: rpm,
            yAxisName: "Throttle",
            yAxisUnit: "%",
            yAxis: throttle,
            values: zeroMap,
            limits: .init(minimum: -8, maximum: 4, step: 0.5, unit: "°")
        )
        let oneDimensionalY = [0.0]
        let leanCutoff = CalibrationMap(
            name: "Traction-control lean-angle cutoff",
            xAxisName: "Ride mode",
            xAxisUnit: "",
            xAxis: rideModes.indices.map(Double.init),
            yAxisName: "Curve",
            yAxisUnit: "",
            yAxis: oneDimensionalY,
            values: [18, 20, 22, 24],
            limits: .init(minimum: 0, maximum: 45, step: 1, unit: "°")
        )
        let speed = [40.0, 80.0, 120.0, 160.0, 220.0, 280.0]
        let angle = [0.0, 15.0, 30.0, 45.0, 55.0]
        var slipValues: [Double] = []
        for bank in angle {
            for velocity in speed {
                slipValues.append((velocity * bank / 45.0 * 0.05).rounded())
            }
        }
        let slip = CalibrationMap(
            name: "Slip correction",
            xAxisName: "Front-wheel speed",
            xAxisUnit: "km/h",
            xAxis: speed,
            yAxisName: "Lean angle",
            yAxisUnit: "°",
            yAxis: angle,
            values: slipValues,
            limits: .init(minimum: 0, maximum: 30, step: 0.5, unit: "km/h")
        )
        let sections = CalibrationMap(
            name: "Section damping factor",
            xAxisName: "Track distance",
            xAxisUnit: "m",
            xAxis: [0, 500, 1_000, 1_500, 2_000, 2_500],
            yAxisName: "Factor",
            yAxisUnit: "%",
            yAxis: oneDimensionalY,
            values: Array(repeating: 100, count: 6),
            limits: .init(minimum: 0, maximum: 200, step: 5, unit: "%")
        )

        return CalibrationProject(
            metadata: .init(
                name: "Demo race setup",
                author: "Race Calibration Studio",
                notes: "Fictional offline sample. No vehicle calibration data is included."
            ),
            motorcycle: .init(
                displayName: "2011 BMW S 1000 RR",
                model: "S 1000 RR (K46)",
                vinSuffix: "",
                notes: "Vehicle profile only. The included map values remain fictional offline examples.",
                capabilities: Set(Capability.allCases)
            ),
            injection: .init(
                lambdaControlDisabled: false,
                overrunFuelCutoffDisabled: false,
                engineBrakeLevel: 2,
                mixtureCorrection: mixture
            ),
            ignition: .init(knockControlDisabled: false, timingOffset: ignition),
            traction: .init(
                frontTyreRadiusMM: 301,
                rearTyreRadiusMM: 326,
                gripByMode: [.rain: 1.25, .sport: 1.4, .race: 1.55, .slick: 1.7],
                leanAngleCutoff: leanCutoff,
                slipCorrection: slip
            ),
            launchShift: .init(
                launchRPM: 8_000,
                launchSpeedThresholdKPH: 90,
                shiftTorqueBuildFactor: 1,
                pitLaneLimiterRPM: 6_500
            ),
            damping: .init(
                baseByMode: [.rain: .dynamic, .sport: .dynamic, .race: .track, .slick: .track],
                frontFactorPercent: 100,
                rearCompressionPercent: 100,
                rearReboundPercent: 100,
                trackLengthMeters: 2_500,
                sectionDamping: sections
            ),
            abs: .init(presetByMode: [.rain: .sport, .sport: .sport, .race: .race, .slick: .slick])
        )
    }
}
