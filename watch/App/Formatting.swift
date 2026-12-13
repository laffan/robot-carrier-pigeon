import Foundation

extension Date {
    /// "9:41" today, "Mon" this week, "Dec 3" otherwise.
    var listStamp: String {
        let cal = Calendar.current
        if cal.isDateInToday(self) { return formatted(date: .omitted, time: .shortened) }
        if let days = cal.dateComponents([.day], from: cal.startOfDay(for: self), to: cal.startOfDay(for: Date())).day, days < 7 {
            return formatted(.dateTime.weekday(.abbreviated))
        }
        return formatted(.dateTime.month(.abbreviated).day())
    }
}

/// An error as a line a person can act on. Connection problems get their own
/// message, since away from the iPhone the watch needs Wi-Fi or cellular.
func friendlyMessage(_ error: Error) -> String {
    if let e = error as? URLError {
        switch e.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .cannotFindHost,
             .cannotConnectToHost, .timedOut, .internationalRoamingOff:
            return "No connection. Away from your iPhone, the watch needs Wi-Fi or cellular."
        default:
            break
        }
    }
    return error.localizedDescription
}
