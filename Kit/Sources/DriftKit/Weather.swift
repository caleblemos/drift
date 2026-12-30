import Foundation

/// The weather over the island, in the few kinds it can draw.
public enum Weather: String, CaseIterable, Codable, Sendable {
    case clear, partly, overcast, rain, snow, storm

    /// From a WMO weather code, which is what Open-Meteo reports. Fog reads as overcast and drizzle as rain.
    public init(wmo code: Int) {
        switch code {
        case 0, 1: self = .clear
        case 2: self = .partly
        case 3, 45, 48: self = .overcast
        case 51...67, 80...82: self = .rain
        case 71...77, 85, 86: self = .snow
        case 95...99: self = .storm
        default: self = .partly
        }
    }

    /// How hard it is coming down, 0 when nothing falls.
    public static func intensity(wmo code: Int) -> Double {
        switch code {
        case 51, 56, 61, 66, 71, 80, 85: 0.35
        case 53, 63, 73, 77: 0.6
        case 55, 57, 65, 67, 75, 81, 86, 95: 0.85
        case 82, 96, 99: 1
        default: 0
        }
    }
}

/// The part of the day, from the real sunrise and sunset.
public enum Period: String, CaseIterable, Codable, Sendable { case dawn, day, dusk, night }

public struct Sun: Codable, Hashable, Sendable {
    public var rise: Date
    public var set: Date
    public init(rise: Date, set: Date) { self.rise = rise; self.set = set }

    /// Without a place: up at 6:45, down at 18:30.
    public static func byClock(_ now: Date, calendar: Calendar = .current) -> Sun {
        let midnight = calendar.startOfDay(for: now)
        return Sun(rise: midnight.addingTimeInterval(6.75 * 3600), set: midnight.addingTimeInterval(18.5 * 3600))
    }

    /// The same times carried to the day `now` is in, so an old reading still turns the sky at the right hour.
    private func around(_ now: Date) -> Sun {
        let days = ((now.timeIntervalSince(rise) + now.timeIntervalSince(set)) / 2 / 86400).rounded()
        return Sun(rise: rise.addingTimeInterval(days * 86400), set: set.addingTimeInterval(days * 86400))
    }

    /// Dawn runs around sunrise and dusk around sunset.
    public func period(at now: Date) -> Period {
        let sun = around(now)
        switch now {
        case sun.rise.addingTimeInterval(-40 * 60)..<sun.rise.addingTimeInterval(50 * 60): return .dawn
        case sun.rise.addingTimeInterval(50 * 60)..<sun.set.addingTimeInterval(-50 * 60): return .day
        case sun.set.addingTimeInterval(-50 * 60)..<sun.set.addingTimeInterval(35 * 60): return .dusk
        default: return .night
        }
    }

    /// How far across the sky the sun is, or the moon at night: 0 rising, 1 setting.
    public func path(at now: Date) -> Double {
        let sun = around(now)
        if period(at: now) != .night { return min(1, max(0, now.timeIntervalSince(sun.rise) / sun.set.timeIntervalSince(sun.rise))) }
        let down = now < sun.rise ? sun.set.addingTimeInterval(-86400) : sun.set
        return min(1, max(0, now.timeIntervalSince(down) / (86400 - sun.set.timeIntervalSince(sun.rise))))
    }
}

/// One look at the weather, kept between launches so the right sky shows from the first frame.
public struct WeatherReading: Codable, Equatable, Sendable {
    public var code: Int
    /// Kilometres an hour.
    public var wind: Double
    public var sun: Sun
    public var fetched: Date

    public init(code: Int, wind: Double, sun: Sun, fetched: Date) {
        self.code = code
        self.wind = wind
        self.sun = sun
        self.fetched = fetched
    }

    public func isStale(at now: Date) -> Bool { now.timeIntervalSince(fetched) > 20 * 60 }
}

/// Open-Meteo: free, no key. The place is rounded to a tenth of a degree, about 10 km, before it leaves the phone.
public enum OpenMeteo {
    static func url(latitude: Double, longitude: Double) -> URL {
        var parts = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        func rounded(_ value: Double) -> String { String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), value) }
        parts.queryItems = [
            .init(name: "latitude", value: rounded(latitude)), .init(name: "longitude", value: rounded(longitude)),
            .init(name: "current", value: "weather_code,wind_speed_10m"), .init(name: "daily", value: "sunrise,sunset"),
            .init(name: "timezone", value: "auto"), .init(name: "timeformat", value: "unixtime"), .init(name: "forecast_days", value: "1")
        ]
        return parts.url!
    }

    static func reading(from data: Data, at now: Date) throws -> WeatherReading {
        struct Answer: Decodable {
            struct Current: Decodable { let weather_code: Int, wind_speed_10m: Double }
            struct Daily: Decodable { let sunrise: [Double], sunset: [Double] }
            let current: Current, daily: Daily
        }
        let answer = try JSONDecoder().decode(Answer.self, from: data)
        // Near the poles a day can have neither.
        var sun: Sun?
        if let rise = answer.daily.sunrise.first, let set = answer.daily.sunset.first, set > rise {
            sun = Sun(rise: Date(timeIntervalSince1970: rise), set: Date(timeIntervalSince1970: set))
        }
        return WeatherReading(code: answer.current.weather_code, wind: answer.current.wind_speed_10m, sun: sun ?? .byClock(now), fetched: now)
    }

    public static func look(latitude: Double, longitude: Double) async throws -> WeatherReading {
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: URLRequest(url: url(latitude: latitude, longitude: longitude), timeoutInterval: 15))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try reading(from: data, at: .now)
    }
}
