import Foundation
import Testing
@testable import DriftKit

@Suite struct Skies {
    private let rise = Date(timeIntervalSince1970: 1_798_642_800), day = 86400.0
    private var sun: Sun { Sun(rise: rise, set: rise.addingTimeInterval(9.5 * 3600)) }

    @Test func codesLandOnTheirWeather() {
        #expect([0, 2, 45, 61, 73, 95, 1234].map(Weather.init(wmo:)) == [.clear, .partly, .overcast, .rain, .snow, .storm, .partly])
        #expect(Weather.intensity(wmo: 65) > Weather.intensity(wmo: 51) && Weather.intensity(wmo: 3) == 0)
    }

    @Test func thePeriodFollowsTheSun() {
        let hours: [(Double, Period)] = [(-2, .night), (-0.5, .dawn), (0.5, .dawn), (4, .day), (9, .dusk), (10, .dusk), (12, .night)]
        for (hour, period) in hours {
            #expect(sun.period(at: rise.addingTimeInterval(hour * 3600)) == period)
            // A reading from days ago, or one for tomorrow, still turns the sky at the right hour.
            #expect(sun.period(at: rise.addingTimeInterval(hour * 3600 + 5 * day)) == period)
            #expect(sun.period(at: rise.addingTimeInterval(hour * 3600 - day)) == period)
        }
    }

    @Test func anAnswerBecomesAReading() throws {
        let json = #"{"current":{"time":1,"weather_code":63,"wind_speed_10m":22.4},"daily":{"sunrise":[1798642800],"sunset":[1798677000]}}"#
        let reading = try OpenMeteo.reading(from: Data(json.utf8), at: rise)
        #expect(Weather(wmo: reading.code) == .rain && reading.wind == 22.4 && reading.sun == sun)
        #expect(!reading.isStale(at: rise.addingTimeInterval(600)) && reading.isStale(at: rise.addingTimeInterval(1300)))
    }

    @Test func onlyARoughPlaceLeavesThePhone() {
        let url = OpenMeteo.url(latitude: 37.774912, longitude: -122.419418).absoluteString
        #expect(url.contains("latitude=37.8") && url.contains("longitude=-122.4") && !url.contains("37.77") && !url.contains("122.41"))
    }
}
