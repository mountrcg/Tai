import Foundation

struct Carbs {
    /// Carb ratio schedule in grams, for looking up many timestamps
    struct PreparedSchedule {
        private let sorted: [(offset: Int, ratio: Decimal?)]

        init(_ carbRatios: CarbRatios) {
            sorted = carbRatios.schedule
                .sorted { $0.offset < $1.offset }
                .map { ($0.offset, Carbs.gramsPerUnit($0.ratio, units: carbRatios.units)) }
        }

        /// Returns nil when the schedule has no valid ratio at this time
        func carbRatio(at timestamp: Date) throws -> Decimal? {
            guard let minutes = timestamp.minutesSinceMidnight else {
                throw CalendarError.invalidCalendar
            }
            return (sorted.last { $0.offset <= minutes } ?? sorted.last)?.ratio
        }
    }

    static func carbRatioLookup(carbRatio: CarbRatios, now: Date) -> Decimal? {
        // Get last schedule as default
        guard let lastSchedule = carbRatio.schedule.last else { return nil }
        var currentRatio = lastSchedule.ratio

        // Find matching schedule for current time
        do {
            for (curr, next) in zip(carbRatio.schedule, carbRatio.schedule.dropFirst()) {
                if try now.isMinutesFromMidnightWithinRange(lowerBound: curr.offset, upperBound: next.offset) {
                    currentRatio = curr.ratio
                    break
                }
            }
        } catch {
            warning(.algorithm, "Carb ratio lookup failed", error: error)
            return nil
        }

        guard let grams = gramsPerUnit(currentRatio, units: carbRatio.units) else {
            warning(.algorithm, "Carb ratio \(currentRatio) is outside 1-150")
            return nil
        }
        return grams
    }

    /// Returns nil for a ratio outside 1-150; exchanges are converted to grams
    private static func gramsPerUnit(_ ratio: Decimal, units: CarbUnit) -> Decimal? {
        guard ratio >= 1, ratio <= 150 else { return nil }
        switch units {
        case .exchanges:
            return 12 / ratio
        case .grams:
            return ratio
        }
    }
}
