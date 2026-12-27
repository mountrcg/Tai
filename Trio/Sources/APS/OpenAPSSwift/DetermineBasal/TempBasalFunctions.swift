import Foundation

enum TempBasalFunctionError: LocalizedError, Equatable {
    case invalidBasalRateOnProfile

    var errorDescription: String? {
        switch self {
        case .invalidBasalRateOnProfile:
            return "The currentBasal, maxBasal, or maxDailyBasal wasn't set on Profile"
        }
    }
}

enum TempBasalFunctions {
    /// Drops the binary error a basal rate picks up on its way from the pump's `Double`: a pump's
    /// 0.57 reaches the algorithm as 0.56999999999999998976 or, back from storage, as
    /// 0.5700000000000001, and both come out as 0.57.
    ///
    /// Snaps to significant digits rather than a fixed scale, because a concentration-scaled grid
    /// carries valid rates finer than a milliunit (0.0425 U/hr at U10 on a 0.025 pump).
    static func roundRate(_ rate: Decimal) -> Decimal {
        // NaN (`Decimal` has no infinity) has no magnitude to normalize; pass it through untouched
        // as the fixed-scale rounding did, rather than invent a rate
        guard rate.isFinite, !rate.isZero else { return rate }
        var magnitude = 0
        var scaled = abs(rate)
        while scaled >= 10 {
            scaled /= 10
            magnitude += 1
        }
        while scaled < 1 {
            scaled *= 10
            magnitude -= 1
        }
        return rate.rounded(scale: rateSignificantDigits - 1 - magnitude)
    }

    /// Sits between the 15 digits a `Double` round-trips (`DBL_DIG`), past which conversion noise
    /// starts, and the 5 any pump grid rate needs, concentration-scaled included; both margins are
    /// pinned in `BasalRateConversionTests`.
    static let rateSignificantDigits = 12

    /// Rounds a basal rate to the nearest rate the paired pump can deliver.
    ///
    /// Nearest, not floored as `PumpManager.roundToSupportedBasalRate` does: on a uniform grid it
    /// reproduces JS `round-basal.js`, which rounds half up. Zero seeds the search because every
    /// pump can hold a zero temp, and a pod's table starts at 0.05 without listing one.
    ///
    /// Pass `maxSafeBasal` for a rate that has been capped to it: nearest-rounding (ties up) can
    /// emit a grid point above an off-grid cap (1.03 on a 0.05 grid -> 1.05), so the result is then
    /// floored to the nearest supported rate at or below the cap instead.
    static func roundBasal(profile: Profile, basalRate: Decimal, maxSafeBasal: Decimal? = nil) -> Decimal {
        // No pump paired: leave the rate alone beyond keeping reason strings readable. Keep five
        // decimal places because a concentrated-insulin rate can carry two digits beyond a U100
        // pump rate.
        guard !profile.supportedBasalRates.isEmpty else {
            return basalRate.rounded(scale: 5, roundingMode: .down)
        }

        let rounded = basalRate.nearestSupportedBasalRate(in: profile.supportedBasalRates)
        guard let maxSafeBasal, rounded > maxSafeBasal else { return rounded }
        return maxSafeBasal.flooredToSupportedBasalRate(in: profile.supportedBasalRates)
    }

    /// defines the max safe basal rate given a profile
    static func getMaxSafeBasalRate(profile: Profile) throws -> Decimal {
        // use default values if either of these are NaN
        let maxDailySafetyMultiplier = profile.maxDailySafetyMultiplier.isNaN ? 3 : profile.maxDailySafetyMultiplier
        let currentBasalSafetyMultiplier = profile.currentBasalSafetyMultiplier.isNaN ? 4 : profile.currentBasalSafetyMultiplier

        guard let currentBasal = profile.currentBasal, let maxDailyBasal = profile.maxDailyBasal,
              let maxBasal = profile.maxBasal
        else {
            throw TempBasalFunctionError.invalidBasalRateOnProfile
        }

        return min(
            maxBasal,
            maxDailySafetyMultiplier * maxDailyBasal,
            currentBasalSafetyMultiplier * currentBasal
        )
    }

    static func setTempBasal(
        rate: Decimal,
        duration: Decimal,
        profile: Profile,
        determination: Determination,
        currentTemp: TempBasal,
        iobInputs: KetoProtect.IobInputs = .empty
    ) throws -> Determination {
        var determination = determination
        let maxSafeBasal = try getMaxSafeBasalRate(profile: profile)

        var rate = rate
        if rate < 0 {
            rate = 0
        } else if rate > maxSafeBasal {
            rate = maxSafeBasal
        }

        var suggestedRate = roundBasal(profile: profile, basalRate: rate, maxSafeBasal: maxSafeBasal)

        let keto = KetoProtect.apply(
            rate: suggestedRate,
            profile: profile,
            iobInputs: iobInputs
        )
        suggestedRate = keto.rate
        if !keto.reason.isEmpty {
            determination.reason = keto.reason + determination.reason
        }

        // KetoProtect's floor (up to 2 U/hr) can raise the rate back above maxSafeBasal after the
        // initial cap. Re-floor onto the grid at or below the cap so a conflicting keto floor cannot
        // defeat the safety cap; passing the cap floors (never ties up, e.g. 1.03 -> 1.00 not 1.05).
        if suggestedRate > maxSafeBasal {
            suggestedRate = roundBasal(profile: profile, basalRate: maxSafeBasal, maxSafeBasal: maxSafeBasal)
        }

        if Decimal(currentTemp.duration) > (duration - 10),
           currentTemp.duration <= 120,
           suggestedRate <= currentTemp.rate * 1.2,
           suggestedRate >= currentTemp.rate * 0.8,
           duration > 0
        {
            determination
                .reason += " \(currentTemp.duration)m left and \(currentTemp.rate) ~ req \(suggestedRate)U/hr: no temp required"
            return determination
        }

        if suggestedRate == profile.currentBasal {
            if profile.skipNeutralTemps {
                if currentTemp.duration > 0 {
                    determination
                        .reason = determination.reason +
                        ". Suggested rate is same as profile rate, a temp basal is active, canceling current temp"
                    determination.duration = 0
                    determination.rate = 0
                    return determination
                } else {
                    determination
                        .reason = determination.reason +
                        ". Suggested rate is same as profile rate, no temp basal is active, doing nothing"
                    return determination
                }
            } else {
                determination.reason = determination.reason + ". Setting neutral temp basal of \(profile.currentBasal ?? 0)U/hr"
                determination.duration = duration
                determination.rate = suggestedRate
                return determination
            }
        } else {
            determination.duration = duration
            determination.rate = suggestedRate
            return determination
        }
    }
}
