import Foundation
import Testing

@testable import Trio

/// Every case runs in English and German; locale should only swap the decimal point for a comma.
@Suite("Insulin Formatting") struct InsulinFormattingTests {
    private let english = Locale(identifier: "en_US")
    private let german = Locale(identifier: "de_DE")

    private func format(_ value: Decimal, _ style: Decimal.FormatStyle) -> (english: String, german: String) {
        (value.formatted(style.locale(english)), value.formatted(style.locale(german)))
    }

    @Test("Each supported pump step shows exactly", arguments: [
        ("0.1", "2.3"), ("0.05", "0.35"), ("0.025", "1.025"), ("0.0125", "0.0125"),
        ("0.005", "0.005"), ("0.0025", "0.0025"), ("0.0025", "1.2375"), ("0.001", "0.001"), ("0.1", "2")
    ]) func supportedStep(increment: String, value: String) {
        let amount = Decimal(string: value)!
        let formatted = format(amount, .insulin(increment: Decimal(string: increment)!))
        #expect(formatted.english == value)
        #expect(formatted.german == value.replacing(".", with: ","))
    }

    @Test("Adjacent fine steps stay distinguishable", arguments: [
        ("0.0025", "0.0025", "0.003"), ("0.0125", "0.0125", "0.013")
    ]) func adjacentValues(increment: String, step: String, neighbour: String) {
        let style = Decimal.FormatStyle.insulin(increment: Decimal(string: increment)!)
        #expect(format(Decimal(string: step)!, style).english == step)
        #expect(format(Decimal(string: neighbour)!, style).english == neighbour)
        #expect(format(Decimal(string: step)!, style) != format(Decimal(string: neighbour)!, style))
    }

    @Test("Confirmation label parses back to the amount it confirms", arguments: [
        ("0.0025", "3.0075"), ("0.0125", "0.0125"), ("0.025", "4.975"), ("0.05", "0.05"), ("0.1", "10")
    ]) func confirmationAgreesWithAmount(increment: String, value: String) {
        let amount = Decimal(string: value)!
        let formatted = format(amount, .insulin(increment: Decimal(string: increment)!))
        #expect(Decimal(string: formatted.english, locale: english) == amount)
        #expect(Decimal(string: formatted.german, locale: german) == amount)
    }

    @Test("Typed amount keeps the bolus field's digits on a coarser pump") func typedAmountOnCoarsePump() {
        let style = Decimal.FormatStyle.insulin(fractionDigits: max(Decimal.maxFractionDigits(for: 0.1), 3))
        #expect(format(Decimal(string: "1.25")!, style).english == "1.25")
    }

    @Test("The finest of several steps wins", arguments: [
        ("0.025", "0.25", "2.25"), ("0.1", "0.05", "0.05"), ("0.05", "0.025", "0.075")
    ]) func finestStep(pumpIncrement: String, otherIncrement: String, value: String) {
        let style = Decimal.FormatStyle.insulin(
            increment: Decimal(string: pumpIncrement)!,
            Decimal(string: otherIncrement)!
        )
        #expect(format(Decimal(string: value)!, style).english == value)
    }
}
