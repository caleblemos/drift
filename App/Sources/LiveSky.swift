import CoreLocation
import DriftKit
import SwiftUI

typealias Mood = Period

/// What hangs over the island: the part of the day, the weather, and where the sun or moon has got to.
struct Sky: Hashable {
    var mood: Mood
    var weather = Weather.clear
    /// How hard it rains or snows, 0 to 1.
    var fall = 0.0
    /// Kilometres an hour. The sea follows it.
    var wind = 8.0
    /// 0 rising, 1 setting.
    var path: Double

    /// Good weather at a typical moment, for pictures and set pieces.
    static func fair(_ mood: Mood) -> Sky { Sky(mood: mood, path: mood == .dawn ? 0.1 : mood == .dusk ? 0.88 : 0.5) }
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
                   wind: fresh?.wind ?? 8, path: (sun.path(at: now) * 200).rounded() / 200)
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
    /// How much the clouds take out of the colours.
    private var veil: Double {
        switch weather {
        case .clear: 0
        case .partly: 0.1
        case .overcast: 0.62
        case .rain: 0.7
        case .snow: 0.55
        case .storm: 0.86
        }
    }

    private var grey: [Color] {
        let storm = weather == .storm
        return switch mood {
        case .day: storm ? [Color(hex: 0x2F4150), Color(hex: 0x516675), Color(hex: 0x8B9BA0)] : [Color(hex: 0x9DB3BF), Color(hex: 0xC2D0D6), Color(hex: 0xDCE3E3)]
        case .dawn: storm ? [Color(hex: 0x35445A), Color(hex: 0x68758A), Color(hex: 0xA79FA2)] : [Color(hex: 0xA5B1C0), Color(hex: 0xC9CCD4), Color(hex: 0xDFDAD6)]
        case .dusk: [Color(hex: 0x3B4059), Color(hex: 0x6E6880), Color(hex: 0xA38D8E)]
        case .night: [Color(hex: 0x0A141F), Color(hex: 0x152534), Color(hex: 0x2B3D4A)]
        }
    }

    var air: [Color] { zip(mood.sky, grey).map { $0.mix(with: $1, by: veil) } }
    var sea: [Color] { zip(mood.sea, [grey[1], grey[0], Color(hex: 0x12303D)]).map { $0.mix(with: $1, by: veil * 0.5) } }
    var tint: Color { mood.tint.mix(with: mood == .night ? Color(hex: 0x50667F) : Color(hex: 0xA9B6BF), by: veil * 0.55) }
    var words: Color { mood == .dusk || mood == .night || weather == .storm ? .white : Color(hex: 0x0A2A33) }
    var isDark: Bool { words == .white }
    var sunlight: Double {
        switch weather {
        case .clear: 1
        case .partly: 0.95
        case .overcast: 0.4
        case .rain: 0.22
        case .snow: 0.45
        case .storm: 0.06
        }
    }
    var swell: Double { min(2.3, max(weather == .storm ? 1.7 : 0.75, 0.6 + wind / 20)) }
    var clouds: Int {
        switch weather {
        case .clear: 0
        case .partly: 4
        case .overcast, .snow: 7
        case .rain: 8
        case .storm: 9
        }
    }
    var cloud: (top: Color, bottom: Color) {
        let storm = weather == .storm || weather == .rain
        return switch mood {
        case .day: storm ? (Color(hex: 0xB4C2CA), Color(hex: 0x7F919D)) : (.white, Color(hex: 0xD6E4EA))
        case .dawn: storm ? (Color(hex: 0xBCBDC9), Color(hex: 0x8C90A2)) : (Color(hex: 0xFFF6F2), Color(hex: 0xEBCFD6))
        case .dusk: storm ? (Color(hex: 0x837D95), Color(hex: 0x57546F)) : (Color(hex: 0xE7A7AE), Color(hex: 0x9C6D96))
        case .night: storm ? (Color(hex: 0x33475A), Color(hex: 0x1D2C3B)) : (Color(hex: 0x3F5E78), Color(hex: 0x1F384F))
        }
    }
}

// MARK: Weather

/// Clouds going by on the real wind. The first few keep clear of the words at the top.
struct Clouds: View {
    let sky: Sky
    let still: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: still)) { timeline in
            Canvas { context, size in
                let time = still ? 0 : timeline.date.timeIntervalSinceReferenceDate
                let shade = sky.cloud
                for i in (0..<sky.clouds).reversed() {
                    let a = noise(i, 1), b = noise(i, 2), c = noise(i, 3)
                    let width = size.width * (i < 4 ? 0.26 + 0.16 * a : 0.5 + 0.3 * a), height = width * 0.36
                    let span = size.width + width * 1.4
                    let x = (b * span + Double(i) * 0.29 * span + time * (1.5 + sky.wind * 0.22) * (0.6 + 0.6 * c)).truncatingRemainder(dividingBy: span) - width * 0.7
                    let y = size.height * (i < 4 ? 0.265 + 0.035 * Double(i) + 0.02 * c : 0.02 + 0.045 * Double(i - 4))
                    var cloud = context
                    cloud.opacity = i < 4 ? 0.92 : 0.5
                    cloud.fill(puff(CGRect(x: x, y: y, width: width, height: height)),
                               with: .linearGradient(Gradient(colors: [shade.top, shade.bottom]), startPoint: CGPoint(x: x, y: y), endPoint: CGPoint(x: x, y: y + height)))
                }
            }
        }
    }

    private func puff(_ r: CGRect) -> Path {
        func ball(_ x: Double, _ y: Double, _ d: Double) -> Path {
            Path(ellipseIn: CGRect(x: r.minX + r.width * x - r.height * d / 2, y: r.minY + r.height * y - r.height * d / 2, width: r.height * d, height: r.height * d))
        }
        return Path(roundedRect: CGRect(x: r.minX, y: r.minY + r.height * 0.52, width: r.width, height: r.height * 0.48), cornerRadius: r.height * 0.24)
            .union(ball(0.27, 0.56, 0.66)).union(ball(0.5, 0.42, 0.84)).union(ball(0.72, 0.55, 0.62))
    }
}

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
        let ink: Color = sky.isDark ? .white : Color(hex: 0x3F6474)
        context.stroke(streaks, with: .color(ink.opacity(0.3 + 0.14 * sky.fall)), style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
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
            if !sky.isDark { layer.addFilter(.shadow(color: Color(hex: 0x4B6B7C).opacity(0.5), radius: 1.5)) }
            layer.fill(flakes, with: .color(.white.opacity(near ? 0.95 : 0.8)))
        }
    }
}

/// A bolt behind the island and a soft flash, about every eleven seconds.
struct Lightning: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
            Canvas { context, size in
                let time = timeline.date.timeIntervalSinceReferenceDate, round = Int(time / 11)
                let since = time - Double(round) * 11 - noise(round, 1) * 9.5
                guard (0..<0.9).contains(since) else { return }
                let glow = since < 0.1 ? 1 : max(0, 0.7 * (1 - since / 0.9))
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white.opacity(0.26 * glow)))
                var bolt = Path(), x = size.width * (0.15 + 0.7 * noise(round, 2)), y = size.height * 0.2
                bolt.move(to: CGPoint(x: x, y: y))
                for step in 0..<9 {
                    x += size.width * 0.11 * (noise(round * 31 + step, 3) - 0.5)
                    y += size.height * 0.042
                    bolt.addLine(to: CGPoint(x: x, y: y))
                }
                context.stroke(bolt, with: .color(.white.opacity(0.95 * glow)), style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
            }
        }
    }
}

/// The same scatter every time, from 0 to 1.
func noise(_ i: Int, _ salt: Int) -> Double {
    let value = sin(Double(i) * 12.9898 + Double(salt) * 78.233 + 4.1) * 43758.5453
    return value - value.rounded(.down)
}
