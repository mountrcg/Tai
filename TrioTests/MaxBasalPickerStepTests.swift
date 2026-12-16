import Foundation
import Testing

@testable import Trio

@Suite("Max Basal Picker Step") struct MaxBasalPickerStepTests {
    @Test("Max basal steps by the basal increment, not the bolus increment", arguments: [
        // (bolus, basal, expected max-basal step)
        ("0.1", "0.05", "0.5"), ("0.1", "0.025", "0.25"), ("0.05", "0.01", "0.1"),
        ("0.01", "0.001", "0.01"), ("0.025", "0.0025", "0.025"), ("0.05", "0.0125", "0.125")
    ]) func maxBasalStep(bolus: String, basal: String, expected: String) {
        let settings = DecimalPickerSettings(
            bolusIncrementValue: Decimal(string: bolus)!,
            basalIncrementValue: Decimal(string: basal)!
        )
        #expect(settings.maxBasal.step == Decimal(string: expected)!)
    }

    @Test("Bolus-bounded limits ignore the basal increment") func bolusLimitsUnchanged() {
        let coarse = DecimalPickerSettings(bolusIncrementValue: 0.05, basalIncrementValue: 0.05)
        let fine = DecimalPickerSettings(bolusIncrementValue: 0.05, basalIncrementValue: 0.001)
        #expect(coarse.maxBolus.step == fine.maxBolus.step)
        #expect(coarse.maxIOB.step == fine.maxIOB.step)
    }

    @Test("Wheel values stay in range and on the basal grid", arguments: ["0.05", "0.025", "0.01", "0.0025", "0.001"])
    func wheelValues(basal: String) {
        let increment = Decimal(string: basal)!
        let setting = DecimalPickerSettings(bolusIncrementValue: 0.1, basalIncrementValue: increment).maxBasal
        let values = PickerSettingsProvider.shared.generatePickerValues(from: setting, units: .mgdL)
        #expect(values.first == setting.min)
        #expect(values.allSatisfy { $0 >= setting.min && $0 <= setting.max })
        #expect(values.allSatisfy { ($0 / increment).rounded(scale: 0, roundingMode: .plain) * increment == $0 })
        #expect(values.contains(2))
    }
}
