import UIKit
import CoreLocation

/// Clock plus current weather from Open-Meteo (free, no API key).
final class WidgetPanel: NSObject, CLLocationManagerDelegate {
    let panel: SpatialPanel
    private let time = makeLabel("--:--", size: 76, weight: .bold)
    private let date = makeLabel("", size: 22, color: Theme.dim)
    private let temp = makeLabel("--°", size: 56, weight: .bold)
    private let icon = makeLabel("⛅", size: 50)
    private let cond = makeLabel("Getting weather…", size: 21, weight: .semibold)
    private let detail = makeLabel("", size: 17, color: Theme.dim)
    private let location = CLLocationManager()
    private var timer: Timer?
    private var lastWeather = Date.distantPast

    override init() {
        let chrome = PanelChromeView(title: "Today", symbol: "clock", contentSize: CGSize(width: 420, height: 300))
        panel = SpatialPanel(chrome: chrome, widthMeters: 0.34, distance: 1.3)
        super.init()
        let weatherRow = hstack([temp, UIView(), icon])
        weatherRow.distribution = .fill
        let col = vstack([time, date, weatherRow, cond, detail], spacing: 4)
        col.setCustomSpacing(18, after: date)
        chrome.content.addSubview(col)
        col.pin(to: chrome.content, insets: UIEdgeInsets(top: 4, left: 12, bottom: 8, right: 12))
        location.delegate = self
        location.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    func start() {
        tick()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.tick() }
        if location.authorizationStatus == .notDetermined { location.requestWhenInUseAuthorization() }
        else { location.requestLocation() }
    }

    private func tick() {
        let now = Date()
        time.text = now.formatted(date: .omitted, time: .shortened)
        date.text = now.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))
        if now.timeIntervalSince(lastWeather) > 15 * 60, location.authorizationStatus != .notDetermined { location.requestLocation() }
    }

    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        switch m.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways: m.requestLocation()
        case .denied, .restricted: cond.text = "Allow location in Settings for weather"
        default: break
        }
    }

    func locationManager(_ m: CLLocationManager, didUpdateLocations locs: [CLLocation]) {
        guard let l = locs.last else { return }
        lastWeather = Date()
        Task { await fetch(l) }
    }

    func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {
        cond.text = "Location unavailable"
    }

    private struct Forecast: Decodable {
        struct Current: Decodable { let temperature_2m: Double; let weather_code: Int; let relative_humidity_2m: Int; let wind_speed_10m: Double }
        struct Daily: Decodable { let temperature_2m_max: [Double]; let temperature_2m_min: [Double] }
        let current: Current; let daily: Daily
    }

    @MainActor private func fetch(_ l: CLLocation) async {
        let c = l.coordinate
        let s = "https://api.open-meteo.com/v1/forecast?latitude=\(c.latitude)&longitude=\(c.longitude)&current=temperature_2m,weather_code,relative_humidity_2m,wind_speed_10m&daily=temperature_2m_max,temperature_2m_min&forecast_days=1&timezone=auto"
        guard let url = URL(string: s) else { return }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            let f = try JSONDecoder().decode(Forecast.self, from: data)
            let (ic, txt) = Self.describe(f.current.weather_code)
            temp.text = "\(Int(f.current.temperature_2m.rounded()))°"
            icon.text = ic
            cond.text = "\(txt) · H \(Int(f.daily.temperature_2m_max.first?.rounded() ?? 0))° L \(Int(f.daily.temperature_2m_min.first?.rounded() ?? 0))°"
            detail.text = "Humidity \(f.current.relative_humidity_2m)% · Wind \(Int(f.current.wind_speed_10m.rounded())) km/h"
        } catch {
            cond.text = "Weather unavailable right now"
        }
    }

    static func describe(_ c: Int) -> (String, String) {
        switch c {
        case 0: return ("☀️", "Clear")
        case 1...2: return ("⛅", "Partly cloudy")
        case 3: return ("☁️", "Cloudy")
        case 45...48: return ("🌫️", "Fog")
        case 51...57: return ("🌦️", "Drizzle")
        case 61...67: return ("🌧️", "Rain")
        case 71...77: return ("❄️", "Snow")
        case 80...82: return ("🌦️", "Showers")
        default: return ("⛈️", "Thunderstorm")
        }
    }
}

final class HelpPanel {
    let panel: SpatialPanel

    init() {
        let chrome = PanelChromeView(title: "Controls", symbol: "hand.raised", contentSize: CGSize(width: 460, height: 520))
        panel = SpatialPanel(chrome: chrome, widthMeters: 0.4, distance: 1.3)
        let rows: [(String, String)] = [
            ("Point", "Aim your index finger at a button and hold still. After a second a ring fills; when it's full, it presses"),
            ("Pinch", "Thumb + index together presses whatever the cursor is on"),
            ("Pinch + move", "On a title bar: move the screen. On a web page: scroll"),
            ("Two-hand pinch", "While moving a screen, pinch with the other hand and pull apart to resize"),
            ("Open palm", "Hold your palm open and still to open the app launcher"),
            ("Fist", "Closes the launcher"),
            ("Headset", "Press the headset button to click the centre dot; hold it and turn your head to drag. Look down for the menu"),
            ("VR recenter", "Tap Recenter, look where you want the wall of screens, then touch the screen (or press the headset button) to confirm"),
        ]
        let col = vstack(rows.map { title, body in
            let t = makeLabel(title, size: 19, weight: .bold, color: Theme.accent)
            let b = makeLabel(body, size: 17, color: Theme.dim)
            return vstack([t, b], spacing: 2)
        }, spacing: 12)
        chrome.content.addSubview(col)
        col.pin(to: chrome.content, insets: UIEdgeInsets(top: 4, left: 12, bottom: 4, right: 12))
    }
}
