import CoreLocation
import DriftKit
import SwiftUI

typealias Mood = Period

/// What hangs over the island: the part of the day and the weather.
struct Sky: Hashable {
    var mood: Mood
    var weather = Weather.clear
    /// How hard it rains or snows, 0 to 1.
    var fall = 0.0
    /// Kilometres an hour. The sea follows it.
    var wind = 8.0
}

/// The sky where the phone is. It asks for a rough place once, looks at the weather when the app comes forward and the last
/// look is over 20 minutes old, and turns the hour every minute. Without a place it goes by the clock.
@MainActor @Observable
final class LiveSky: NSObject, CLLocationManagerDelegate {
    static let shared = LiveSky()

    private(set) var sky: Sky
    private(set) var isPlaced = false
    @ObservationIgnored private var reading: WeatherReading?
    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var looking = false
    @ObservationIgnored private var ticker: Task<Void, Never>?

    private override init() {
        reading = UserDefaults.standard.data(forKey: "weather").flatMap { try? JSONDecoder().decode(WeatherReading.self, from: $0) }
        sky = Self.sky(reading, at: .now)
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyReduced
    }

    private static func sky(_ reading: WeatherReading?, at now: Date) -> Sky {
        #if DEBUG
        if let held = Demo.sky { return held }
        #endif
        let sun = reading?.sun ?? .byClock(now)
        // Weather from yesterday is worse than none. The sun's times still hold.
        let fresh = reading.flatMap { now.timeIntervalSince($0.fetched) < 6 * 3600 ? $0 : nil }
        return Sky(mood: sun.period(at: now), weather: fresh.map { Weather(wmo: $0.code) } ?? .clear, fall: fresh.map { Weather.intensity(wmo: $0.code) } ?? 0,
                   wind: fresh?.wind ?? 8)
    }

    func refresh() {
        turn()
        if ticker == nil {
            ticker = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(60))
                    self?.turn()
                }
            }
        }
        #if DEBUG
        if ProcessInfo.processInfo.environment["DRIFT_DEMO"] != nil { return }
        #endif
        isPlaced = [.authorizedWhenInUse, .authorizedAlways].contains(manager.authorizationStatus)
        guard reading?.isStale(at: .now) ?? true else { return }
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() } else if isPlaced { manager.requestLocation() }
    }

    private func turn() {
        let next = Self.sky(reading, at: .now)
        if next != sky { sky = next }
    }

    private func look(_ place: CLLocationCoordinate2D) {
        guard !looking else { return }
        looking = true
        Task {
            defer { looking = false }
            guard let fresh = try? await OpenMeteo.look(latitude: place.latitude, longitude: place.longitude) else { return }
            reading = fresh
            UserDefaults.standard.set(try? JSONEncoder().encode(fresh), forKey: "weather")
            turn()
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            isPlaced = [.authorizedWhenInUse, .authorizedAlways].contains(self.manager.authorizationStatus)
            if isPlaced, reading?.isStale(at: .now) ?? true { self.manager.requestLocation() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let place = locations.last?.coordinate else { return }
        Task { @MainActor in look(place) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}

// MARK: Light

extension Sky {
    /// The photograph for it. Rain and snow fall in front of the overcast one.
    var plate: String {
        let look = switch weather {
        case .clear: "clear"
        case .partly: "partly"
        case .overcast, .rain, .snow: "overcast"
        case .storm: "storm"
        }
        return "\(mood.rawValue)-\(look)"
    }

    /// Multiplied over the things on the beach, which were taken in daylight.
    var tint: Color {
        let light = switch mood {
        case .dawn: Color(hex: 0xF3DCD2)
        case .day: Color.white
        case .dusk: Color(hex: 0xE3AE98)
        case .night: Color(hex: 0x54708F)
        }
        let grey = mood == .night ? Color(hex: 0x40546A) : mood == .dusk ? Color(hex: 0x8A8496) : Color(hex: 0xB4BEC4)
        return switch weather {
        case .clear, .partly: light
        case .overcast, .rain, .snow: light.mix(with: grey, by: 0.7)
        case .storm: light.mix(with: mood == .day || mood == .dawn ? Color(hex: 0x7F8D96) : grey, by: 0.9)
        }
    }

    /// Behind the words at the top.
    var shade: Color { Color(hex: 0x03202B).opacity(mood == .day && plate.hasSuffix("overcast") ? 0.46 : 0.34) }
    /// Whether the fire and the lamps show.
    var isLit: Bool { mood == .dusk || mood == .night || weather == .storm }
    var swell: Double { min(2.3, max(weather == .storm ? 1.7 : 0.75, 0.6 + wind / 20)) }
}

// MARK: Weather

/// Rain or snow that lands on the sea.
struct Falling: View {
    let sky: Sky
    /// How far down the sea starts, in points.
    let surface: Double

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
            Canvas { context, size in
                let time = timeline.date.timeIntervalSinceReferenceDate
                if sky.weather == .snow { snow(context, size, time) } else { rain(context, size, time) }
            }
        }
    }

    private func rain(_ context: GraphicsContext, _ size: CGSize, _ time: Double) {
        let slant = min(0.45, 0.06 + sky.wind / 130)
        var streaks = Path(), rings = Path()
        for i in 0..<Int(40 + 120 * sky.fall) {
            let land = surface + (size.height - surface) * 0.42 * noise(i, 4)
            let part = (time * (1.1 + 0.6 * noise(i, 2)) + noise(i, 3)).truncatingRemainder(dividingBy: 1)
            let x = noise(i, 1) * (size.width + 160) - 80
            if part < 0.8 {
                let y = -30 + (land + 30) * part / 0.8, length = 12 + 16 * noise(i, 5)
                streaks.move(to: CGPoint(x: x + (y - land) * slant, y: y))
                streaks.addLine(to: CGPoint(x: x + (y - land - length) * slant, y: y - length))
            } else {
                let grown = (part - 0.8) / 0.2
                rings.addEllipse(in: CGRect(x: x - 7 * grown, y: land - 2.2 * grown, width: 14 * grown, height: 4.4 * grown))
            }
        }
        context.stroke(streaks, with: .color(.white.opacity(0.24 + 0.14 * sky.fall)), style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
        context.stroke(rings, with: .color(.white.opacity(0.38)), lineWidth: 1)
    }

    private func snow(_ context: GraphicsContext, _ size: CGSize, _ time: Double) {
        for near in [false, true] {
            var flakes = Path()
            for i in 0..<Int(40 + 80 * sky.fall) where (noise(i, 5) > 0.72) == near {
                let land = surface + (size.height - surface) * 0.3 * noise(i, 4)
                let part = (time * (0.07 + 0.05 * noise(i, 2)) * (near ? 1.4 : 1) + noise(i, 3)).truncatingRemainder(dividingBy: 1)
                let x = noise(i, 1) * (size.width + 60) - 30 + 14 * sin(time * 0.6 + Double(i)) + part * sky.wind * 1.6
                let radius = near ? 2.6 + 1.6 * noise(i, 6) : 1 + 1.1 * noise(i, 6)
                flakes.addEllipse(in: CGRect(x: x.truncatingRemainder(dividingBy: size.width + 30) - radius, y: -10 + (land + 10) * part - radius, width: radius * 2, height: radius * 2))
            }
            var layer = context
            layer.addFilter(.blur(radius: near ? 1.3 : 0.5))
            layer.fill(flakes, with: .color(.white.opacity(near ? 0.95 : 0.8)))
        }
    }
}

/// Lightning inside the clouds, about every eleven seconds.
struct Flash: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate, round = Int(time / 11)
            let since = time - Double(round) * 11 - noise(round, 1) * 9.5
            let glow = !(0..<0.9).contains(since) ? 0 : since < 0.08 ? 1 : since < 0.16 ? 0.25 : max(0, 0.8 * (1 - since / 0.9))
            GeometryReader { proxy in
                RadialGradient(colors: [Color(hex: 0xEAF2FF).opacity(0.75 * glow), Color(hex: 0xBBD0F0).opacity(0.16 * glow)],
                               center: UnitPoint(x: 0.25 + 0.5 * noise(round, 2), y: 0.36), startRadius: 0, endRadius: proxy.size.width * 0.55)
            }
            .blendMode(.plusLighter)
        }
    }
}

/// The same scatter every time, from 0 to 1.
func noise(_ i: Int, _ salt: Int) -> Double {
    let value = sin(Double(i) * 12.9898 + Double(salt) * 78.233 + 4.1) * 43758.5453
    return value - value.rounded(.down)
}
