import Foundation

/// Fits the equalizer's curve to the ten fixed bands of VLC's equalizer, which plays video.
enum EQGraphicFit {

    private struct Point {
        let frequency: Double
        /// Each band's response at this frequency, as a complex number.
        let responses: [(real: Double, imaginary: Double)]
    }

    static let gainRange: ClosedRange<Double> = -20.0...20.0
    private static let frequencies: [Double] = (0..<10).map { 31.25 * pow(2.0, Double($0)) }

    /// Points across the octave around each band, so narrow bells between two bands still count.
    private static let points: [[Point]] = frequencies.map { center in
        (-4...4).map { step in
            let frequency = min(center * pow(2.0, Double(step) / 8.0), EQBand.maximumFrequency)
            return Point(frequency: frequency, responses: frequencies.map { response(of: $0, at: frequency) })
        }
    }

    /// The gains in decibels for VLC's bands, from lowest to highest.
    static func gains(for bands: [EQBand]) -> [Double] {
        let targets = points.map { points in
            points.reduce(0.0) { $0 + max(EQResponse.decibels(of: bands, at: $1.frequency), -40.0) }
                / Double(points.count)
        }
        var gains = targets.map(clamped)
        for _ in 0..<30 {
            let amplitudes = gains.map { pow(10.0, $0 / 20.0) - 1.0 }
            for index in gains.indices {
                let current = points[index].reduce(0.0) { $0 + decibels(at: $1, amplitudes: amplitudes) }
                    / Double(points[index].count)
                gains[index] = clamped(gains[index] + (targets[index] - current) * 0.6)
            }
        }
        return gains
    }

    private static func clamped(_ gain: Double) -> Double {
        min(max(gain, gainRange.lowerBound), gainRange.upperBound)
    }

    private static func decibels(at point: Point, amplitudes: [Double]) -> Double {
        var real = 1.0, imaginary = 0.0
        for (amplitude, response) in zip(amplitudes, point.responses) {
            real += amplitude * response.real
            imaginary += amplitude * response.imaginary
        }
        return 10.0 * log10(max(real * real + imaginary * imaginary, 1e-12))
    }

    /// VLC's band pass filter, one octave wide.
    private static func response(of center: Double, at frequency: Double) -> (real: Double, imaginary: Double) {
        let centerOmega = 2.0 * .pi * center / EQResponse.sampleRate
        let edgeOmega = centerOmega / 2.0.squareRoot()
        let width = (cos(edgeOmega) - cos(centerOmega)) / sin(edgeOmega)
        let omega = 2.0 * .pi * frequency / EQResponse.sampleRate
        let detuning = (cos(centerOmega) - cos(omega)) / (width * sin(omega))
        let scale = 1.0 / (1.0 + detuning * detuning)
        return (scale, -detuning * scale)
    }
}
