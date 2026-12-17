import Foundation

/// A chat's day headers and message times, as the iPad's `ChatTime`: the header where a day starts reads Today, Yesterday,
/// else the date with its weekday, and its year when it isn't this one; the time under a message is the hour on this Mac's
/// clock. Both in the app's language, never this Mac's.
enum ChatDay {
    static func heading(_ date: Date, words: Words, now: Date = Date(), calendar: Calendar = .current,
                        region: String? = Locale.current.regionCode) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return words.line("calendar.today") }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return words.line("chat.day.yesterday")
        }
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        let formatter = DateFormatter()
        formatter.locale = AppDates.locale(words, region: region)
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate(sameYear ? "EEEMMMd" : "EEEMMMdy")
        return formatter.string(from: date)
    }

    static func time(_ date: Date, words: Words, zone: TimeZone = .current, region: String? = Locale.current.regionCode,
                     twentyFour: Bool = HourCycle.macTwentyFour) -> String {
        let formatter = DateFormatter()
        formatter.locale = AppDates.locale(words, region: region)
        formatter.timeZone = zone
        formatter.setLocalizedDateFormatFromTemplate(twentyFour ? "Hm" : "hm")
        return formatter.string(from: date)
    }

    /// A deadline ("answer by …"): its time alone when it's today in `zone`, otherwise its day with it in the app's language
    /// ("Wed, 16 Dec, 14:05"), since a held call can wait up to 7 days and a time alone reads as today. The pattern is the
    /// platform's own for the template, so each language orders it its own way.
    static func deadline(_ date: Date, words: Words, zone: TimeZone = .current, now: Date = Date(), region: String? = Locale.current.regionCode,
                         twentyFour: Bool = HourCycle.macTwentyFour) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        if calendar.isDate(date, inSameDayAs: now) { return time(date, words: words, zone: zone, region: region, twentyFour: twentyFour) }
        let formatter = DateFormatter()
        formatter.locale = AppDates.locale(words, region: region)
        formatter.timeZone = zone
        // Another year's day names its year too ("Sat, 2 Jan 2027, 14:05"), as Android's `answerByWords`.
        let year = calendar.component(.year, from: date) == calendar.component(.year, from: now) ? "" : "y"
        formatter.setLocalizedDateFormatFromTemplate(year + "EEEdMMM" + (twentyFour ? "Hm" : "hm"))
        return formatter.string(from: date)
    }
}
