import Foundation
import LoopKit

/// Converts the user's U100 insulin-unit caps to and from the pump-volume limits a pump enforces,
/// for the `syncDeliveryLimits` boundary.
///
/// `maxBolus` / `maxBasal` stay U100-equivalent caps everywhere inside Tai, but a pump reads
/// `DeliveryLimits` as pump volume. Diluted insulin needs more volume for the same dose, so a U100
/// cap `M` syncs as `M / c` (`V ≤ M/c ⇔ U ≤ M`): at U50 a 10 U cap sends 20 volume, at U200 5. The
/// read-back reverses it (`× c`), so a kit that returns its own pump-volume limits (Dana) is stored
/// back as a U100 cap. The app cap is never lowered to `min(M, M·c)`.
enum DeliveryLimitsResolver {
    static func pumpVolumeLimits(from settings: PumpSettings, concentration: Decimal) -> DeliveryLimits {
        DeliveryLimits(
            maximumBasalRate: LoopQuantity(
                unit: .internationalUnitsPerHour,
                doubleValue: Double(settings.maxBasal / concentration)
            ),
            maximumBolus: LoopQuantity(
                unit: .internationalUnit,
                doubleValue: Double(settings.maxBolus / concentration)
            )
        )
    }

    static func u100Settings(
        fromReported reported: DeliveryLimits,
        requested: PumpSettings,
        concentration: Decimal
    ) -> PumpSettings {
        let maxBolus = reported.maximumBolus
            .map { Decimal($0.doubleValue(for: .internationalUnit)) * concentration }
            ?? requested.maxBolus
        let maxBasal = reported.maximumBasalRate
            .map { Decimal($0.doubleValue(for: .internationalUnitsPerHour)) * concentration }
            ?? requested.maxBasal
        return PumpSettings(
            insulinActionCurve: requested.insulinActionCurve,
            maxBolus: maxBolus,
            maxBasal: maxBasal
        )
    }
}
