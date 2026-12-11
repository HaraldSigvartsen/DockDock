import SwiftUI

// What the Weather tile's one Open-Meteo request now carries besides the temperature: day or night, wind, feels-like,
// the next hours and the coming days. Still one request per city every 15 minutes, still only while a weather widget
// is on a dock (WeatherModel.swift is in Widgets.swift); the Forecast widget reads the same reading.

extension WeatherModel.Reading {
    /// Every number inside what a thermometer or anemometer can say (±100 °C, 0…500 km/h, 0…100 %), so a damaged saved
    /// reading or a silly server answer can't make `Int(x.rounded())` crash the tile.
    func clamped() -> WeatherModel.Reading {
        func c(_ x: Double, _ lo: Double = -100, _ hi: Double = 100) -> Double { x.isFinite ? min(hi, max(lo, x)) : 0 }
        var r = self
        r.temp = c(temp)
        r.feelsLike = feelsLike.map { c($0) }
        r.wind = wind.map { c($0, 0, 500) }
        r.windDirection = windDirection.map { c($0, 0, 360) }
        r.hourly = hourly.map { var h = $0; h.temp = c(h.temp); h.precip = c(h.precip, 0, 100); return h }
        r.daily = daily.map {
            var d = $0; d.high = c(d.high); d.low = c(d.low); d.precip = c(d.precip, 0, 100); d.uv = d.uv.map { c($0, 0, 100) }; return d
        }
        return r
    }
}

struct WMHour: Codable, Equatable {
    var time: Date
    var temp: Double
    var code: Int
    /// Chance of precipitation, 0…100.
    var precip: Double
}

struct WMDay: Codable, Equatable {
    var date: Date
    var high: Double
    var low: Double
    var code: Int
    var precip: Double
    var sunrise: Date?
    var sunset: Date?
    var uv: Double?
}

enum WMWeatherFeed {
    static let currentFields = "temperature_2m,weather_code,is_day,wind_speed_10m,wind_direction_10m,apparent_temperature"

    /// Added to the request: 24 hours and 7 days, times in the city's own time zone.
    static var extraQuery: [URLQueryItem] {
        [.init(name: "hourly", value: "temperature_2m,weather_code,precipitation_probability"),
         .init(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,sunrise,sunset,uv_index_max"),
         .init(name: "forecast_hours", value: "24"), .init(name: "forecast_days", value: "7"),
         .init(name: "timezone", value: "auto")]
    }

    private struct Response: Decodable {
        struct Current: Decodable {
            let temperature_2m: Double
            let weather_code: Int
            let is_day: Int?
            let wind_speed_10m: Double?
            let wind_direction_10m: Double?
            let apparent_temperature: Double?
        }
        struct Hourly: Decodable {
            let time: [String]
            let temperature_2m: [Double?]
            let weather_code: [Int?]
            let precipitation_probability: [Double?]?
        }
        struct Daily: Decodable {
            let time: [String]
            let weather_code: [Int?]
            let temperature_2m_max: [Double?]
            let temperature_2m_min: [Double?]
            let precipitation_probability_max: [Double?]?
            let sunrise: [String?]?
            let sunset: [String?]?
            let uv_index_max: [Double?]?
        }
        let current: Current
        let hourly: Hourly?
        let daily: Daily?
        let utc_offset_seconds: Int?
    }

    /// Open-Meteo answers with local times such as "2026-12-10T14:00" and the zone's offset next to them.
    static func parseTime(_ s: String, offset: Int) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: offset)
        f.dateFormat = s.count > 10 ? "yyyy-MM-dd'T'HH:mm" : "yyyy-MM-dd"
        return f.date(from: s)
    }

    static func decode(_ data: Data, fetched: Date) -> WeatherModel.Reading? {
        guard let r = try? JSONDecoder().decode(Response.self, from: data) else { return nil }
        let off = r.utc_offset_seconds ?? 0
        var out = WeatherModel.Reading(temp: r.current.temperature_2m, code: r.current.weather_code, fetched: fetched)
        out.isDay = (r.current.is_day ?? 1) != 0
        out.wind = r.current.wind_speed_10m
        out.windDirection = r.current.wind_direction_10m
        out.feelsLike = r.current.apparent_temperature
        if let h = r.hourly {
            for (i, ts) in h.time.enumerated() {
                guard i < h.temperature_2m.count, let temp = h.temperature_2m[i], let t = parseTime(ts, offset: off) else { continue }
                out.hourly.append(WMHour(time: t, temp: temp, code: (i < h.weather_code.count ? h.weather_code[i] : nil) ?? 0,
                                         precip: (h.precipitation_probability.flatMap { i < $0.count ? $0[i] : nil }) ?? 0))
            }
        }
        if let d = r.daily {
            for (i, ds) in d.time.enumerated() {
                guard i < d.temperature_2m_max.count, i < d.temperature_2m_min.count,
                      let hi = d.temperature_2m_max[i], let lo = d.temperature_2m_min[i], let day = parseTime(ds, offset: off) else { continue }
                out.daily.append(WMDay(date: day, high: hi, low: lo, code: (i < d.weather_code.count ? d.weather_code[i] : nil) ?? 0,
                                       precip: (d.precipitation_probability_max.flatMap { i < $0.count ? $0[i] : nil }) ?? 0,
                                       sunrise: d.sunrise.flatMap { i < $0.count ? $0[i] : nil }.flatMap { parseTime($0, offset: off) },
                                       sunset: d.sunset.flatMap { i < $0.count ? $0[i] : nil }.flatMap { parseTime($0, offset: off) },
                                       uv: d.uv_index_max.flatMap { i < $0.count ? $0[i] : nil }))
            }
        }
        return out.clamped()
    }

    /// Compass word for a wind direction in degrees ("N", "NE" …).
    static func compass(_ degrees: Double) -> String {
        let names = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        let i = Int(((degrees.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) + 22.5) / 45) % 8
        return names[i]
    }

    /// A made-up reading for gallery previews (a mild day in the north, rain coming).
    static func sample(now: Date = Date()) -> WeatherModel.Reading {
        var r = WeatherModel.Reading(temp: 11, code: 2, fetched: now)
        r.isDay = true; r.wind = 4.8; r.windDirection = 225; r.feelsLike = 9
        let hour = Calendar.current.dateInterval(of: .hour, for: now)?.start ?? now
        let codes = [2, 2, 3, 3, 61, 61, 3, 2]
        let temps: [Double] = [11, 12, 12, 11, 10, 9, 9, 8]
        let precip: [Double] = [0, 0, 10, 20, 60, 70, 30, 10]
        for i in 0..<8 {
            r.hourly.append(WMHour(time: hour.addingTimeInterval(Double(i) * 3 * 3600), temp: temps[i], code: codes[i], precip: precip[i]))
        }
        let day = Calendar.current.startOfDay(for: now)
        let dc = [2, 61, 3, 0, 71, 3, 2]
        let hi: [Double] = [12, 10, 9, 13, 2, 5, 8], lo: [Double] = [6, 5, 4, 5, -2, 0, 3]
        for i in 0..<7 {
            r.daily.append(WMDay(date: day.addingTimeInterval(Double(i) * 86400), high: hi[i], low: lo[i], code: dc[i],
                                 precip: [10, 70, 30, 0, 60, 20, 10][i],
                                 sunrise: day.addingTimeInterval(Double(i) * 86400 + 8 * 3600),
                                 sunset: day.addingTimeInterval(Double(i) * 86400 + 15.5 * 3600), uv: 1))
        }
        return r
    }
}
