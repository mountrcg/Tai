import Foundation
import LoopKit
import Testing

@testable import Trio

/// Pins `DeliveryLimitsResolver`, the single source the `syncDeliveryLimits` boundary uses in
/// `DeviceDataManager`, `UnitsLimitsSettingsProvider`, `PumpConfigProvider` and
/// `NightscoutConfigProvider`. `maxBolus` / `maxBasal` stay U100 insulin-unit caps; the pump reads
/// `DeliveryLimits` as pump volume, so the boundary sends `M / c` and scales the read-back `× c`.
@Suite("Delivery Limits Sync Tests") struct DeliveryLimitsSyncTests {
    private let basalUnit = LoopUnit.internationalUnitsPerHour
    private let bolusUnit = LoopUnit.internationalUnit

    private func makeSettings(maxBasal: Decimal, maxBolus: Decimal) -> PumpSettings {
        PumpSettings(insulinActionCurve: 6, maxBolus: maxBolus, maxBasal: maxBasal)
    }

    // MARK: - U100 (concentration 1) keeps the raw caps

    @Test("maxBasal maps to maximumBasalRate in U/hr at U100") func testMaxBasalMapping() {
        let limits = DeliveryLimitsResolver.pumpVolumeLimits(from: makeSettings(maxBasal: 5.0, maxBolus: 10.0), concentration: 1)
        #expect(limits.maximumBasalRate?.doubleValue(for: basalUnit) == 5.0)
    }

    @Test("maxBolus maps to maximumBolus in U at U100") func testMaxBolusMapping() {
        let limits = DeliveryLimitsResolver.pumpVolumeLimits(from: makeSettings(maxBasal: 5.0, maxBolus: 10.0), concentration: 1)
        #expect(limits.maximumBolus?.doubleValue(for: bolusUnit) == 10.0)
    }

    /// The derived limit must be the user's configured value, not the `PumpInitialSettings` default.
    @Test("User-configured limit is preserved, not collapsed to the 2 U/hr default") func testDoesNotFallBackToDefault() {
        let configuredMaxBasal: Decimal = 3.0
        let defaultMaxBasal = PumpConfig.PumpInitialSettings.default.maxBasalRateUnitsPerHour

        let limits = DeliveryLimitsResolver.pumpVolumeLimits(from: makeSettings(maxBasal: configuredMaxBasal, maxBolus: 10.0), concentration: 1)

        #expect(limits.maximumBasalRate?.doubleValue(for: basalUnit) == Double(configuredMaxBasal))
        #expect(limits.maximumBasalRate?.doubleValue(for: basalUnit) != defaultMaxBasal)
    }

    /// The derived limit must be the user's configured value, not the `PumpInitialSettings` default.
    @Test("User-configured bolus limit is preserved, not collapsed to the default") func testBolusDoesNotFallBackToDefault() {
        let configuredMaxBolus: Decimal = 25.0
        let defaultMaxBolus = PumpConfig.PumpInitialSettings.default.maxBolusUnits

        let limits = DeliveryLimitsResolver.pumpVolumeLimits(from: makeSettings(maxBasal: 3.0, maxBolus: configuredMaxBolus), concentration: 1)

        #expect(limits.maximumBolus?.doubleValue(for: bolusUnit) == Double(configuredMaxBolus))
        #expect(limits.maximumBolus?.doubleValue(for: bolusUnit) != defaultMaxBolus)
    }

    // MARK: - Send direction: DeliveryLimits = M / c, B / c (pump volume)

    /// U50 (c = 0.5): a 10 U cap must reach the pump as 20 volume (20 × 0.5 = 10 U), so the pump
    /// enforces the user's cap instead of halving it to 5 U.
    @Test("U50 sends doubled pump-volume limits for the same insulin-unit cap") func testDilutedSend() {
        let limits = DeliveryLimitsResolver.pumpVolumeLimits(from: makeSettings(maxBasal: 2.0, maxBolus: 10.0), concentration: 0.5)
        #expect(limits.maximumBolus?.doubleValue(for: bolusUnit) == 20.0)
        #expect(limits.maximumBasalRate?.doubleValue(for: basalUnit) == 4.0)
    }

    /// U200 (c = 2): a 10 U cap must reach the pump as 5 volume (5 × 2 = 10 U).
    @Test("U200 sends halved pump-volume limits for the same insulin-unit cap") func testConcentratedSend() {
        let limits = DeliveryLimitsResolver.pumpVolumeLimits(from: makeSettings(maxBasal: 2.0, maxBolus: 10.0), concentration: 2)
        #expect(limits.maximumBolus?.doubleValue(for: bolusUnit) == 5.0)
        #expect(limits.maximumBasalRate?.doubleValue(for: basalUnit) == 1.0)
    }

    // MARK: - Read-back direction: stored U100 cap = reported pump volume × c

    private func reported(maxBasal: Double, maxBolus: Double) -> DeliveryLimits {
        DeliveryLimits(
            maximumBasalRate: LoopQuantity(unit: .internationalUnitsPerHour, doubleValue: maxBasal),
            maximumBolus: LoopQuantity(unit: .internationalUnit, doubleValue: maxBolus)
        )
    }

    /// A kit that echoes the sent pump-volume limits round-trips back to the original U100 caps.
    @Test("Echoing kit read-back restores the U100 caps at U50") func testEchoReadBack() {
        let requested = makeSettings(maxBasal: 2.0, maxBolus: 10.0)
        let stored = DeliveryLimitsResolver.u100Settings(
            fromReported: reported(maxBasal: 4.0, maxBolus: 20.0),
            requested: requested,
            concentration: 0.5
        )
        #expect(stored.maxBolus == 10.0)
        #expect(stored.maxBasal == 2.0)
    }

    /// Dana ignores the sent limits and returns the pump's own pump-volume numbers; they must be
    /// scaled by `c` before being stored as U100 caps, never stored raw.
    @Test("Dana-style read-back scales the pump's own limits by concentration") func testDanaReadBack() {
        let requested = makeSettings(maxBasal: 2.0, maxBolus: 10.0)
        let stored = DeliveryLimitsResolver.u100Settings(
            fromReported: reported(maxBasal: 3.0, maxBolus: 25.0),
            requested: requested,
            concentration: 0.5
        )
        #expect(stored.maxBolus == 12.5)
        #expect(stored.maxBasal == 1.5)
    }

    @Test("Dana-style read-back at U200 scales down") func testDanaReadBackConcentrated() {
        let requested = makeSettings(maxBasal: 2.0, maxBolus: 10.0)
        let stored = DeliveryLimitsResolver.u100Settings(
            fromReported: reported(maxBasal: 3.0, maxBolus: 20.0),
            requested: requested,
            concentration: 2
        )
        #expect(stored.maxBolus == 40.0)
        #expect(stored.maxBasal == 6.0)
    }

    /// Missing reported values fall back to the requested (U100) caps without scaling.
    @Test("Missing reported limits fall back to the requested caps") func testReadBackFallback() {
        let requested = makeSettings(maxBasal: 2.0, maxBolus: 10.0)
        let empty = DeliveryLimits(maximumBasalRate: nil, maximumBolus: nil)
        let stored = DeliveryLimitsResolver.u100Settings(fromReported: empty, requested: requested, concentration: 0.5)
        #expect(stored.maxBolus == 10.0)
        #expect(stored.maxBasal == 2.0)
    }

    /// The app cap itself is never lowered to `min(M, M·c)`: at U50 that would halve a 10 U cap.
    @Test("App cap stays M, never min(M, M*c)") func testAppCapUnchanged() {
        let requested = makeSettings(maxBasal: 2.0, maxBolus: 10.0)
        let stored = DeliveryLimitsResolver.u100Settings(
            fromReported: DeliveryLimitsResolver.pumpVolumeLimits(from: requested, concentration: 0.5),
            requested: requested,
            concentration: 0.5
        )
        #expect(stored.maxBolus == 10.0)
        #expect(stored.maxBolus != 5.0)
    }

    @Test("Fine-grid basal limits round-trip exactly at U10 and U50", arguments: [
        ("0.0425", "0.1", 0.425),
        ("0.0125", "0.5", 0.025)
    ])
    func fineGridRoundTrip(value: String, factor: String, expectedVolume: Double) {
        let basal = Decimal(string: value)!
        let concentration = Decimal(string: factor)!
        let requested = makeSettings(maxBasal: basal, maxBolus: 10)
        let limits = DeliveryLimitsResolver.pumpVolumeLimits(from: requested, concentration: concentration)
        #expect(limits.maximumBasalRate?.doubleValue(for: basalUnit) == expectedVolume)
        let stored = DeliveryLimitsResolver.u100Settings(fromReported: limits, requested: requested, concentration: concentration)
        #expect(stored.maxBasal == basal)
    }
}
