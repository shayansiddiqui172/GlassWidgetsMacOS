import Foundation

/// One chapter of the Tao Te Ching (James Legge, 1891 — public domain, Project Gutenberg #216).
/// `number` is the chapter's real position (1–81), stored with the text so the label
/// can never drift from the passage, whatever the shuffle order.
struct TaoChapter: Codable, Sendable, Hashable {
    let number: Int
    let text: String     // full chapter
    let excerpt: String  // 1–4 lines, small widget
    let medium: String   // ~300 characters, whole sentences
    let large: String    // ~800 characters, whole sentences
}

/// SplitMix64: tiny, fast, fully deterministic and seedable (Swift's default RNG is not).
struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

enum TaoStore {
    private struct File: Decodable { let chapters: [TaoChapter] }

    static let chapters: [TaoChapter] = {
        guard let url = Bundle.main.url(forResource: "tao_te_ching", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data) else { return [] }
        return file.chapters.sorted { $0.number < $1.number }
    }()

    static let seed: UInt64 = 0x7A0_7E_C41_9_1891

    /// A fixed permutation of 1...81 (Fisher–Yates driven by SplitMix64).
    static let order: [Int] = {
        var rng = SplitMix64(seed: seed)
        var numbers = Array(1...81)
        for i in stride(from: numbers.count - 1, to: 0, by: -1) {
            let j = Int(rng.next() % UInt64(i + 1))
            numbers.swapAt(i, j)
        }
        return numbers
    }()

    /// Days since 1 Jan 2025 in the user's current calendar/time zone.
    static func dayIndex(for date: Date, calendar: Calendar = .current) -> Int {
        let epoch = calendar.date(from: DateComponents(year: 2025, month: 1, day: 1))!
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: epoch),
                                           to: calendar.startOfDay(for: date)).day ?? 0
        return days
    }

    /// Today's chapter number: each of the 81 appears once before any repeats.
    static func dailyChapterNumber(for date: Date, calendar: Calendar = .current) -> Int {
        let i = dayIndex(for: date, calendar: calendar)
        return order[((i % 81) + 81) % 81]
    }

    static func chapter(_ number: Int) -> TaoChapter? {
        chapters.first { $0.number == number }
    }

    static func nextMidnight(after date: Date, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date))!
    }
}
