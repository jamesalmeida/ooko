import Foundation

/// One child who uses Ooko. Each kid has their own name, age, picture,
/// settings, photos, drawings and Talk conversations (`ProfileStore`).
struct KidProfile: Codable, Identifiable, Equatable {
    static let ageRange = 2...12
    static let defaultAge = 5
    /// How many avatar colors there are (`KidAvatarView`).
    static let colorCount = 6

    let id: UUID
    var name: String
    var age: Int
    /// Avatar color when there is no picture, and the ring around a picture.
    var colorIndex: Int
    /// A selfie or a picture a parent chose, saved in the kid's folder.
    var hasPicture: Bool
    let createdAt: Date
    /// Their birthday as "yyyy-MM-dd": a day on the calendar, the same on
    /// every device and in every time zone. With it, Ooko works out their age
    /// (and `age` is only the number chosen before a birthday was added).
    var birthday: String?
    /// When the name, age, color, picture or settings last changed. With
    /// iCloud sync, the newest change wins.
    var modifiedAt: Date?
    /// When the picture last changed, so it is only uploaded when it did.
    var pictureModifiedAt: Date?

    init(
        id: UUID = UUID(),
        name: String,
        age: Int,
        colorIndex: Int = 0,
        hasPicture: Bool = false,
        createdAt: Date = .now,
        modifiedAt: Date? = nil,
        pictureModifiedAt: Date? = nil,
        birthday: String? = nil
    ) {
        self.id = id
        self.name = name
        self.age = Self.ageRange.contains(age) ? age : Self.defaultAge
        self.colorIndex = colorIndex
        self.hasPicture = hasPicture
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
        self.pictureModifiedAt = pictureModifiedAt
        self.birthday = birthday
    }

    /// Two profiles with the same name on two devices are the same kid.
    var mergeKey: String {
        trimmedName.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Name for the screen; "Friend" until one is typed.
    var displayName: String {
        trimmedName.isEmpty ? "Friend" : trimmedName
    }

    /// First letter for an avatar without a picture.
    var initial: String {
        trimmedName.first.map { String($0).uppercased() } ?? "?"
    }

    /// Whole years old today: from the birthday when there is one, else the
    /// number that was chosen.
    var resolvedAge: Int {
        exactAge()?.years ?? (Self.ageRange.contains(age) ? age : Self.defaultAge)
    }

    // MARK: - Birthday

    static func birthdayString(from date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 2000, parts.month ?? 1, parts.day ?? 1)
    }

    /// The birthday as a date in `calendar` (the start of that day).
    func birthdayDate(calendar: Calendar = .current) -> Date? {
        guard let birthday else { return nil }
        let parts = birthday.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    /// Years and months old on `today`, when there is a birthday.
    func exactAge(on today: Date = .now, calendar: Calendar = .current) -> (years: Int, months: Int)? {
        guard let born = birthdayDate(calendar: calendar) else { return nil }
        let day = calendar.startOfDay(for: today)
        guard born <= day else { return nil }
        let parts = calendar.dateComponents([.year, .month], from: born, to: day)
        return (parts.year ?? 0, parts.month ?? 0)
    }

    /// The whole number of years they are closest to: 3 years and 9 months is
    /// closer to 4. Ooko talks to them as that age.
    func nearestAge(on today: Date = .now, calendar: Calendar = .current) -> Int {
        guard let exact = exactAge(on: today, calendar: calendar) else { return resolvedAge }
        return exact.months >= 6 ? exact.years + 1 : exact.years
    }

    /// Days until their next birthday: 0 on the day itself.
    func daysUntilBirthday(on today: Date = .now, calendar: Calendar = .current) -> Int? {
        guard let born = birthdayDate(calendar: calendar),
              let exact = exactAge(on: today, calendar: calendar)
        else { return nil }
        let day = calendar.startOfDay(for: today)
        // Adding whole years keeps a 29 February birthday on the 28th in other years.
        if exact.years > 0,
           let last = calendar.date(byAdding: .year, value: exact.years, to: born),
           calendar.isDate(last, inSameDayAs: day) {
            return 0
        }
        guard let next = calendar.date(byAdding: .year, value: exact.years + 1, to: born) else { return nil }
        return calendar.dateComponents([.day], from: day, to: calendar.startOfDay(for: next)).day
    }

    /// Days since their last birthday: 0 on the day itself.
    func daysSinceBirthday(on today: Date = .now, calendar: Calendar = .current) -> Int? {
        guard let born = birthdayDate(calendar: calendar),
              let exact = exactAge(on: today, calendar: calendar), exact.years > 0,
              let last = calendar.date(byAdding: .year, value: exact.years, to: born)
        else { return nil }
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: last), to: calendar.startOfDay(for: today)).day
    }

    /// "3 years, 9 months", for a parent.
    func ageDescription(on today: Date = .now, calendar: Calendar = .current) -> String {
        guard let exact = exactAge(on: today, calendar: calendar) else { return "\(resolvedAge)" }
        let years = exact.years == 1 ? "1 year" : "\(exact.years) years"
        guard exact.months > 0 else { return years }
        return years + (exact.months == 1 ? ", 1 month" : ", \(exact.months) months")
    }

    // MARK: - Talk

    static func ageGuidance(for age: Int) -> String {
        switch age {
        case ...4:
            "Use very simple words and short sentences for a preschooler. Be gentle and concrete."
        case 5...7:
            "Use simple clear sentences for early elementary age. Be playful and encouraging."
        default:
            "Use friendly age-appropriate language for an older kid. You can be a bit more curious and explanatory, still keep it short."
        }
    }

    /// Auto-injected name/age lines (not part of the editable style prompt).
    static func makeProfileLines(name: String, age: Int) -> String {
        let nameLine = name.isEmpty
            ? "The child's name is not set yet — call them friend only if you need a warm address."
            : """
            The child's name is \(name).
            Use their name only in your first reply of this conversation (a short hello).
            After that, do not start replies with their name — just answer naturally without naming them every time.
            """
        let resolvedAge = ageRange.contains(age) ? age : defaultAge
        let ageLine = "They are \(resolvedAge) years old. \(ageGuidance(for: resolvedAge))"
        return """
        \(nameLine)
        \(ageLine)
        """
    }

    /// The name and age lines for this kid. With a birthday, Ooko is told
    /// their age in years and months and how near the birthday is. The birth
    /// date itself is never sent.
    func talkLines(on today: Date = .now, calendar: Calendar = .current) -> String {
        guard let exact = exactAge(on: today, calendar: calendar) else {
            return Self.makeProfileLines(name: trimmedName, age: resolvedAge)
        }
        let nameLines = Self.makeProfileLines(name: trimmedName, age: resolvedAge)
            .components(separatedBy: "\n").dropLast().joined(separator: "\n")

        let nearest = nearestAge(on: today, calendar: calendar)
        var age = exact.years == 1 ? "They are 1 year" : "They are \(exact.years) years"
        if exact.months > 0 {
            age += exact.months == 1 ? " and 1 month" : " and \(exact.months) months"
        }
        age += " old"
        if nearest > exact.years { age += " (closer to \(nearest) than \(exact.years))" }
        age += ". \(Self.ageGuidance(for: nearest))"

        var lines = [nameLines, age]
        if let birthdayLine = Self.birthdayLine(
            daysUntil: daysUntilBirthday(on: today, calendar: calendar),
            daysSince: daysSinceBirthday(on: today, calendar: calendar),
            years: exact.years
        ) {
            lines.append(birthdayLine)
        }
        return lines.joined(separator: "\n")
    }

    /// What Ooko is told when a birthday is today, coming up within two
    /// weeks, or just gone.
    static func birthdayLine(daysUntil: Int?, daysSince: Int?, years: Int) -> String? {
        if daysUntil == 0 {
            return "Today is their birthday: they turned \(years) today. Wish them a happy birthday in your first reply."
        }
        if let daysSince, (1...3).contains(daysSince) {
            let when = daysSince == 1 ? "yesterday" : "\(daysSince) days ago"
            return "Their birthday was \(when): they just turned \(years). They may want to tell you about it."
        }
        if let daysUntil, (1...14).contains(daysUntil) {
            let when = daysUntil == 1 ? "tomorrow" : "in \(daysUntil) days"
            return "Their birthday is \(when): they will turn \(years + 1). They may be excited about it. Do not bring it up in every reply."
        }
        return nil
    }
}
