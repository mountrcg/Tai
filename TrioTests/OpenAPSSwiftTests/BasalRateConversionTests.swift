import Foundation
import Testing
@testable import Trio

/// The temp in force (`APSManager.fetchCurrentTempBasal`) and the last temp in pump history
/// (`PumpEventStored.toPumpHistoryEvents`) reach oref by different conversions from the pump's
/// `Double`, so as `Decimal`s they can differ in binary error alone. JS compared them as numbers
/// parsed from the same value, so they matched; the algorithm now rounds both, and the rate it
/// emits, through `TempBasalFunctions.roundRate`, or its currenttemp/lastTemp check cancels the
/// temp once it is ten minutes old. The rounding must keep concentration-scaled rates finer than
/// a milliunit.
@Suite("Basal Rate Conversion Tests") struct BasalRateConversionTests {
    /// What `PumpHistoryStorage` keeps of a pump manager's rate.
    private func stored(_ unitsPerHour: Double) -> NSDecimalNumber {
        Decimal(unitsPerHour) as NSDecimalNumber
    }

    /// The temp in force, as `fetchCurrentTempBasal` builds it from the pump status.
    private func current(_ unitsPerHour: Double) -> Decimal {
        Decimal(unitsPerHour)
    }

    /// The last temp in history, as `toTempBasalPumpHistoryEvent` reads it back.
    private func fromHistory(_ unitsPerHour: Double) -> Decimal {
        Decimal(algorithmValue: stored(unitsPerHour).doubleValue)
    }

    @Test("every rate to the milliunit rounds the same from the pump status and from history")
    func everyMilliunitRateAgrees() {
        let disagreeing = (0 ... 35000).filter { milliunits in
            let unitsPerHour = Double(milliunits) / 1000
            let exact = Decimal(milliunits) / 1000
            return TempBasalFunctions.roundRate(current(unitsPerHour)) != exact
                || TempBasalFunctions.roundRate(fromHistory(unitsPerHour)) != exact
                || TempBasalFunctions.roundRate(stored(unitsPerHour).decimalValue) != exact
        }
        #expect(disagreeing.isEmpty, "milliunit rates that disagree: \(disagreeing.prefix(20))")
    }

    @Test("both binary-error forms of 0.57 U/hr round to 0.57") func binaryErrorDigits() {
        let rate = Decimal(57) / 100
        #expect(TempBasalFunctions.roundRate(Decimal(string: "0.56999999999999998976")!) == rate)
        #expect(TempBasalFunctions.roundRate(Decimal(string: "0.5700000000000001")!) == rate)
    }

    @Test("rounding leaves every rate a supported pump can deliver unchanged") func deliverableRatesUnchanged() {
        var rates: [Decimal] = (0 ... 35000).map { Decimal($0) / 1000 }
        rates.append(contentsOf: PumpRateTables.dana)
        rates.append(contentsOf: PumpRateTables.omnipodEros)
        rates.append(contentsOf: PumpRateTables.flat)
        rates.append(contentsOf: PumpRateTables.minimedPre23)
        rates.append(contentsOf: PumpRateTables.minimedGen23)
        let changed = rates.filter { TempBasalFunctions.roundRate($0) != $0 }
        #expect(changed.isEmpty, "rates changed by rounding: \(changed.prefix(20))")
    }

    @Test("concentration-scaled rates finer than a milliunit survive rounding from every conversion", arguments: [
        Decimal(425) / 10000, Decimal(125) / 10000, Decimal(25) / 10000, Decimal(575) / 10000
    ]) func fineRatesSurvive(rate: Decimal) {
        let unitsPerHour = Double(truncating: rate as NSNumber)
        #expect(TempBasalFunctions.roundRate(rate) == rate)
        #expect(TempBasalFunctions.roundRate(current(unitsPerHour)) == rate)
        #expect(TempBasalFunctions.roundRate(fromHistory(unitsPerHour)) == rate)
        #expect(TempBasalFunctions.roundRate(stored(unitsPerHour).decimalValue) == rate)
    }

    @Test("rounding leaves every concentration-scaled grid rate unchanged") func concentrationGridsUnchanged() {
        let tables = [
            PumpRateTables.dana,
            PumpRateTables.omnipodEros,
            PumpRateTables.flat,
            PumpRateTables.minimedPre23,
            PumpRateTables.minimedGen23
        ]
        let concentrations: [Decimal] = [Decimal(1) / 10, Decimal(1) / 2, 2]
        let changed = tables.flatMap { table in
            concentrations.flatMap { concentration in table.map { $0 * concentration } }
        }.filter { TempBasalFunctions.roundRate($0) != $0 }
        #expect(changed.isEmpty, "rates changed by rounding: \(changed.prefix(20))")
    }

    /// Every grid rate at U100 and scaled for U10, U50 and U200, from 0.0025 up to 70 U/hr.
    private var supportedRates: Set<Decimal> {
        let tables = [
            PumpRateTables.dana,
            PumpRateTables.omnipodEros,
            PumpRateTables.flat,
            PumpRateTables.minimedPre23,
            PumpRateTables.minimedGen23
        ]
        let concentrations: [Decimal] = [1, Decimal(1) / 10, Decimal(1) / 2, 2]
        return Set(tables.flatMap { table in
            concentrations.flatMap { concentration in table.map { $0 * concentration } }
        })
    }

    private func significantDigits(_ rate: Decimal) -> Int {
        let digits = "\(rate)".filter(\.isNumber).drop { $0 == "0" }
        return digits.reversed().drop { $0 == "0" }.count
    }

    @Test("NaN comes back as NaN instead of hanging or becoming a rate") func nanPassesThrough() {
        #expect(TempBasalFunctions.roundRate(.nan).isNaN)
        #expect(TempBasalFunctions.roundRate(.quietNaN).isNaN)
    }

    @Test("extreme finite rates normalize in bounded steps") func extremeRatesTerminate() {
        #expect(TempBasalFunctions.roundRate(.greatestFiniteMagnitude).isFinite)
        #expect(TempBasalFunctions.roundRate(.leastNonzeroMagnitude).isFinite)
        #expect(TempBasalFunctions.roundRate(-Decimal(57) / 100) == -Decimal(57) / 100)
    }

    @Test("up to four ulps of Double error snap back to every supported rate") func doubleNoiseSnapsBack() {
        let ulps = 4
        // zero is exact in a Double, and the subnormals beside it are not relative error
        let failing = supportedRates.filter { $0 > 0 }.filter { rate in
            var below = Double(truncating: rate as NSNumber)
            var above = below
            var noisy = [below]
            for _ in 0 ..< ulps {
                below = below.nextDown
                above = above.nextUp
                noisy += [below, above]
            }
            return noisy.contains { unitsPerHour in
                TempBasalFunctions.roundRate(current(unitsPerHour)) != rate
                    || TempBasalFunctions.roundRate(fromHistory(unitsPerHour)) != rate
                    || TempBasalFunctions.roundRate(stored(unitsPerHour).decimalValue) != rate
            }
        }
        #expect(failing.isEmpty, "rates not recovered: \(failing.sorted().prefix(20))")
    }

    @Test("a relative offset of 1e-10 survives, so the snap stays far inside any grid step")
    func snapWindowIsNarrow() {
        let offset = Decimal(string: "1e-10")!
        let swallowed = supportedRates.filter { $0 > 0 && TempBasalFunctions.roundRate($0 * (1 + offset)) == $0 }
        #expect(swallowed.isEmpty, "offsets swallowed at: \(swallowed.sorted().prefix(20))")
    }

    @Test("supported rates need at most 5 of the significant digits rounding keeps") func gridDigitsBelowBudget() {
        let needed = supportedRates.map(significantDigits).max() ?? 0
        #expect(needed == 5)
        #expect(needed < TempBasalFunctions.rateSignificantDigits)
    }

    @Test("the two conversions really do disagree before rounding") func lossyConversionRegression() {
        // pins why the algorithm rounds both sides, so the rounding isn't dropped as a no-op
        let disagreeing = (10 ... 1500).filter { hundredths in
            let unitsPerHour = Double(hundredths) / 100
            return current(unitsPerHour) != fromHistory(unitsPerHour)
        }
        #expect(!disagreeing.isEmpty)
    }

    @Test("a temp whose two conversions differ in binary error is not cancelled as a mismatch")
    func noCancelOnConversionError() {
        let now = Date()
        let started = now.addingTimeInterval(-15 * 60)
        let currentTemp = TempBasal(duration: 15, rate: current(0.57), temp: .absolute, timestamp: now)
        let lastTemp = IobResult.LastTemp(
            rate: fromHistory(0.57),
            timestamp: started,
            started_at: started,
            date: UInt64(started.timeIntervalSince1970 * 1000),
            duration: 30
        )

        #expect(
            DeterminationGenerator.checkCurrentTempBasalRateSafety(
                currentTemp: currentTemp,
                lastTempTarget: lastTemp,
                currentTime: now
            ) == nil
        )
    }

    @Test("a fine-rate temp whose two conversions differ in binary error is not cancelled", arguments: [
        0.0425, 0.0125
    ]) func noCancelOnFineRateConversionError(unitsPerHour: Double) {
        let now = Date()
        let started = now.addingTimeInterval(-15 * 60)
        let currentTemp = TempBasal(duration: 15, rate: current(unitsPerHour), temp: .absolute, timestamp: now)
        let lastTemp = IobResult.LastTemp(
            rate: fromHistory(unitsPerHour),
            timestamp: started,
            started_at: started,
            date: UInt64(started.timeIntervalSince1970 * 1000),
            duration: 30
        )

        #expect(
            DeterminationGenerator.checkCurrentTempBasalRateSafety(
                currentTemp: currentTemp,
                lastTempTarget: lastTemp,
                currentTime: now
            ) == nil
        )
    }

    @Test("a fine rate and its milliunit neighbour are still a mismatch", arguments: [
        (0.0425, 0.043, "0.0425", "0.043"),
        (0.0125, 0.013, "0.0125", "0.013")
    ]) func fineRateMismatchStillCancels(
        currentRate: Double,
        historyRate: Double,
        currentText: String,
        historyText: String
    ) {
        let now = Date()
        let started = now.addingTimeInterval(-15 * 60)
        let currentTemp = TempBasal(duration: 15, rate: current(currentRate), temp: .absolute, timestamp: now)
        let lastTemp = IobResult.LastTemp(
            rate: fromHistory(historyRate),
            timestamp: started,
            started_at: started,
            date: UInt64(started.timeIntervalSince1970 * 1000),
            duration: 30
        )

        #expect(
            DeterminationGenerator.checkCurrentTempBasalRateSafety(
                currentTemp: currentTemp,
                lastTempTarget: lastTemp,
                currentTime: now
            ) == "Warning: currenttemp rate \(currentText) != lastTemp rate \(historyText) from pumphistory; canceling temp"
        )
    }

    @Test("a real mismatch is still cancelled") func realMismatchStillCancels() {
        let now = Date()
        let started = now.addingTimeInterval(-15 * 60)
        let currentTemp = TempBasal(duration: 15, rate: current(0.57), temp: .absolute, timestamp: now)
        let lastTemp = IobResult.LastTemp(
            rate: fromHistory(0.571),
            timestamp: started,
            started_at: started,
            date: UInt64(started.timeIntervalSince1970 * 1000),
            duration: 30
        )

        #expect(
            DeterminationGenerator.checkCurrentTempBasalRateSafety(
                currentTemp: currentTemp,
                lastTempTarget: lastTemp,
                currentTime: now
            ) == "Warning: currenttemp rate 0.57 != lastTemp rate 0.571 from pumphistory; canceling temp"
        )
    }
}
