import CoreData
import Foundation
import HealthKit
import LoopKit
import LoopKitUI
import Swinject
import Testing
import UIKit
import XCTest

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

        let limits = DeliveryLimitsResolver.pumpVolumeLimits(
            from: makeSettings(maxBasal: configuredMaxBasal, maxBolus: 10.0),
            concentration: 1
        )

        #expect(limits.maximumBasalRate?.doubleValue(for: basalUnit) == Double(configuredMaxBasal))
        #expect(limits.maximumBasalRate?.doubleValue(for: basalUnit) != defaultMaxBasal)
    }

    /// The derived limit must be the user's configured value, not the `PumpInitialSettings` default.
    @Test("User-configured bolus limit is preserved, not collapsed to the default") func testBolusDoesNotFallBackToDefault() {
        let configuredMaxBolus: Decimal = 25.0
        let defaultMaxBolus = PumpConfig.PumpInitialSettings.default.maxBolusUnits

        let limits = DeliveryLimitsResolver.pumpVolumeLimits(
            from: makeSettings(maxBasal: 3.0, maxBolus: configuredMaxBolus),
            concentration: 1
        )

        #expect(limits.maximumBolus?.doubleValue(for: bolusUnit) == Double(configuredMaxBolus))
        #expect(limits.maximumBolus?.doubleValue(for: bolusUnit) != defaultMaxBolus)
    }

    // MARK: - Send direction: DeliveryLimits = M / c, B / c (pump volume)

    /// U50 (c = 0.5): a 10 U cap must reach the pump as 20 volume (20 × 0.5 = 10 U), so the pump
    /// enforces the user's cap instead of halving it to 5 U.
    @Test("U50 sends doubled pump-volume limits for the same insulin-unit cap") func testDilutedSend() {
        let limits = DeliveryLimitsResolver.pumpVolumeLimits(
            from: makeSettings(maxBasal: 2.0, maxBolus: 10.0),
            concentration: 0.5
        )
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

    @Test("Dana-style read-back at U200 scales up by concentration") func testDanaReadBackConcentrated() {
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
    ]) func fineGridRoundTrip(value: String, factor: String, expectedVolume: Double) {
        let basal = Decimal(string: value)!
        let concentration = Decimal(string: factor)!
        let requested = makeSettings(maxBasal: basal, maxBolus: 10)
        let limits = DeliveryLimitsResolver.pumpVolumeLimits(from: requested, concentration: concentration)
        #expect(limits.maximumBasalRate?.doubleValue(for: basalUnit) == expectedVolume)
        let stored = DeliveryLimitsResolver.u100Settings(fromReported: limits, requested: requested, concentration: concentration)
        #expect(stored.maxBasal == basal)
    }
}

/// Records every `pumpSettingsDidChange`; broadcasters hold observers weakly, so the test keeps a strong
/// reference. Fulfills its expectation only on a value matching the supplied predicate, never on the first
/// event that happens to arrive.
private final class PumpSettingsRecorder: PumpSettingsObserver {
    private let lock = NSLock()
    private var match: ((PumpSettings) -> Bool)?
    private var expectation: XCTestExpectation?
    private var captured: PumpSettings?

    /// The fixture-owned event that released the wait, not merely the last value observed.
    var capturedValue: PumpSettings? { lock.withLock { captured } }

    func fulfill(_ expectation: XCTestExpectation, onValueMatching match: @escaping (PumpSettings) -> Bool) {
        lock.withLock {
            self.expectation = expectation
            self.match = match
        }
    }

    func pumpSettingsDidChange(_ pumpSettings: PumpSettings) {
        let pending: XCTestExpectation? = lock.withLock {
            guard let match, match(pumpSettings) else { return nil }
            captured = pumpSettings
            defer { expectation = nil; self.match = nil }
            return expectation
        }
        pending?.fulfill()
    }
}

/// Instance-scoped `Broadcaster`: keeps its own weak observer table instead of the process-global
/// `SwiftNotificationCenter`, so only this fixture's broadcasts reach its observers and a foreign
/// publisher on the global bus cannot satisfy the wait. Retains the real dispatch-queue precondition.
private final class FixtureBroadcaster: Broadcaster {
    private let lock = NSLock()
    private var observers: [String: NSHashTable<AnyObject>] = [:]

    func register<T>(_ protocolType: T.Type, observer: T) {
        let key = "\(protocolType)"
        lock.withLock {
            let table = observers[key] ?? NSHashTable<AnyObject>.weakObjects()
            table.add(observer as AnyObject)
            observers[key] = table
        }
    }

    func unregister<T>(_ protocolType: T.Type, observer: T) {
        lock.withLock { observers["\(protocolType)"]?.remove(observer as AnyObject) }
    }

    func unregister<T>(_ protocolType: T.Type) {
        lock.withLock { observers["\(protocolType)"] = nil }
    }

    func notify<T>(_ protocolType: T.Type, on queue: DispatchQueue, block: @escaping (T) -> Void) {
        dispatchPrecondition(condition: .onQueue(queue))
        let current = lock.withLock { observers["\(protocolType)"]?.allObjects ?? [] }
        for case let observer as T in current {
            block(observer)
        }
    }
}

/// Binds the manager's `@Injected` broadcaster to the fixture instance, so its production notify path
/// reaches the test's recorder rather than the process-global bus.
private final class FixtureBroadcasterAssembly: Assembly {
    private let broadcaster: Broadcaster
    init(broadcaster: Broadcaster) { self.broadcaster = broadcaster }
    func assemble(container: Container) {
        container.register(Broadcaster.self) { _ in self.broadcaster }.inObjectScope(.container)
    }
}

/// Isolates the two eager alert dependencies `injectServices` resolves in `BaseDeviceDataManager`:
/// `SpyAlertManager` keeps `BaseTrioAlertManager` from replacing the shared AlarmKit acknowledgement
/// handler in its init (TrioAlertManager.swift:123), and the history storage is pinned to the fixture's
/// ephemeral suite so its migration never reads or cleans `UserDefaults.standard` (AlertStorage.swift:51).
private final class FixtureAlertServicesAssembly: Assembly {
    private let userDefaults: UserDefaults
    init(userDefaults: UserDefaults) { self.userDefaults = userDefaults }
    func assemble(container: Container) {
        container.register(TrioAlertManager.self) { _ in SpyAlertManager() }.inObjectScope(.container)
        container.register(AlertHistoryStorage.self) { r in
            BaseAlertHistoryStorage(resolver: r, userDefaults: self.userDefaults)
        }.inObjectScope(.container)
    }
}

/// Drives the production attach end to end through a pump double, so a broken forward at the attach
/// boundary is caught — a direct call into `handleSyncedDeliveryLimits` would not reach it.
@Suite("Delivery Limits Attach Integration Tests", .serialized) struct DeliveryLimitsAttachTests {
    private let basalUnit = LoopUnit.internationalUnitsPerHour
    private let bolusUnit = LoopUnit.internationalUnit

    @Test(
        "Production attach forwards the Dana read-back to persist scaled U100 caps and notify",
        .timeLimit(.minutes(1))
    ) @MainActor func testProductionAttachPersistsScaledCapsAndNotifies() async throws {
        // The manager backs its legacy pump key and `@Persisted` state with the injected defaults, so an
        // ephemeral suite keeps the constructor and the attach's legacy-key clear off `UserDefaults.standard`.
        // The pump-state plist is keyed by `pumpStateKey` in Documents; remove it so no host state is left.
        let defaultsSuiteName = "DeliveryLimitsAttachTests.\(UUID().uuidString)"
        let userDefaults = UserDefaults(suiteName: defaultsSuiteName)!
        let pumpStateKey = "DeliveryLimitsAttachTests.\(UUID().uuidString)"
        let pumpStatePlist = FileManager.default
            .urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(pumpStateKey + ".plist")
        defer {
            userDefaults.removePersistentDomain(forName: defaultsSuiteName)
            try? FileManager.default.removeItem(at: pumpStatePlist)
        }

        let coreDataStack = try await CoreDataStack.createForTests()
        let fixtureBroadcaster = FixtureBroadcaster()
        let resolver = TrioApp.makeResolver(adding: [
            TestAssembly(testContext: coreDataStack.newTaskContext()),
            FixtureBroadcasterAssembly(broadcaster: fixtureBroadcaster),
            FixtureAlertServicesAssembly(userDefaults: userDefaults)
        ])

        let storage = resolver.resolve(FileStorage.self)!

        let requested = PumpSettings(insulinActionCurve: 6, maxBolus: 10, maxBasal: 2)
        storage.save(requested, as: OpenAPS.Settings.settings)

        // Dana ignores the sent limits and answers on its own Bluetooth queue with these pump-volume
        // numbers, distinct from both the requested caps and what the attach sent it.
        let reported = DeliveryLimits(
            maximumBasalRate: LoopQuantity(unit: .internationalUnitsPerHour, doubleValue: 3.0),
            maximumBolus: LoopQuantity(unit: .internationalUnit, doubleValue: 25.0)
        )
        let pump = OffQueueDanaPump(reported: reported)

        // Seed the exact increments the attach derives for this pump at U50, so its preference write is a
        // no-op. Otherwise `settingsManager.preferences` changes and `ActiveProfileMirror.shared` mirrors
        // fixture preferences into the host `CoreDataStack.shared` active profile. Must precede the first
        // `SettingsManager` resolve so the seeded values are the ones loaded.
        var seededPreferences = Preferences()
        seededPreferences.bolusIncrement = PumpIncrementResolver.resolve(
            supportedBolusVolumes: pump.supportedBolusVolumes,
            currentIncrement: seededPreferences.bolusIncrement,
            concentration: 0.5
        )
        seededPreferences.basalIncrement = PumpIncrementResolver.resolveBasal(
            supportedBasalRates: pump.supportedBasalRates,
            concentration: 0.5
        )
        storage.save(seededPreferences, as: OpenAPS.Settings.preferences)

        let settingsManager = resolver.resolve(SettingsManager.self)!
        settingsManager.settings.insulinConcentration = 0.5 // U50

        // Skip pump bootstrap: the test installs the fake itself below, so the constructor must not run the
        // nil-reset branch (shared active-profile mirror, shared battery-row deletion) or enable device
        // battery monitoring. The injected suite keeps its `@Persisted` init off `UserDefaults.standard`.
        let ddm = BaseDeviceDataManager(
            resolver: resolver,
            pumpStateKey: pumpStateKey,
            userDefaults: userDefaults,
            bootstrapFromPersistedState: false
        )

        let recorder = PumpSettingsRecorder()
        // The manager resolves this same instance through DI, so its production notify reaches the recorder.
        #expect(resolver.resolve(Broadcaster.self) as? FixtureBroadcaster === fixtureBroadcaster)
        fixtureBroadcaster.register(PumpSettingsObserver.self, observer: recorder)
        defer { fixtureBroadcaster.unregister(PumpSettingsObserver.self, observer: recorder) }

        // A payload-matching broadcast on a separate `FixtureBroadcaster` must not satisfy the fixture
        // recorder, which observes only the injected instance; its own sink confirms the emit fired.
        let foreignObserved = XCTestExpectation(description: "foreign broadcast reached its own observer")
        let foreignSink = PumpSettingsRecorder()
        foreignSink.fulfill(foreignObserved) { $0.maxBasal == 1.5 && $0.maxBolus == 12.5 }
        let foreignIgnored = XCTestExpectation(description: "foreign broadcast does not reach the fixture recorder")
        foreignIgnored.isInverted = true
        recorder.fulfill(foreignIgnored) { $0.maxBasal == 1.5 && $0.maxBolus == 12.5 }
        let foreignBroadcaster = FixtureBroadcaster()
        foreignBroadcaster.register(PumpSettingsObserver.self, observer: foreignSink)
        defer { foreignBroadcaster.unregister(PumpSettingsObserver.self, observer: foreignSink) }
        foreignBroadcaster.notify(PumpSettingsObserver.self, on: .main) {
            $0.pumpSettingsDidChange(PumpSettings(insulinActionCurve: 6, maxBolus: 12.5, maxBasal: 1.5))
        }
        #expect(await XCTWaiter.fulfillment(of: [foreignObserved], timeout: 5) == .completed)
        #expect(await XCTWaiter.fulfillment(of: [foreignIgnored], timeout: 1) == .completed)

        // Bounded wait on the fixture's own scaled caps: a dropped forward at the attach boundary fails
        // here deterministically rather than stranding a continuation until the suite time limit. The
        // fixture broadcaster keeps the production processQueue precondition (Broadcaster.swift:24).
        let notification = XCTestExpectation(description: "pumpSettingsDidChange with scaled U100 caps")
        recorder.fulfill(notification) { $0.maxBasal == 1.5 && $0.maxBolus == 12.5 }

        ddm.pumpManager = pump

        let waitResult = await XCTWaiter.fulfillment(of: [notification], timeout: 5)
        #expect(waitResult == .completed)

        // The attach reaches the pump exactly once, sending M / c = 2 ÷ 0.5 = 4 U/hr and 10 ÷ 0.5 = 20 U.
        #expect(pump.syncCallCount == 1)
        #expect(pump.sentLimits?.maximumBasalRate?.doubleValue(for: basalUnit) == 4.0)
        #expect(pump.sentLimits?.maximumBolus?.doubleValue(for: bolusUnit) == 20.0)

        // 3 U/hr × 0.5 = 1.5, 25 U × 0.5 = 12.5, stored at the settings key as U100 caps.
        let stored = settingsManager.pumpSettings
        #expect(stored.maxBasal == 1.5)
        #expect(stored.maxBolus == 12.5)
        #expect(stored.maxBasal != requested.maxBasal)
        #expect(stored.maxBolus != requested.maxBolus)

        // Assert on the fixture-owned event that released the wait, not whatever arrived last.
        let notified = recorder.capturedValue
        #expect(notified?.maxBasal == 1.5)
        #expect(notified?.maxBolus == 12.5)

        // Seeding kept the attach's preference write a no-op: preferences never changed, so nothing mirrored
        // to the host's shared active profile.
        #expect(settingsManager.preferences == seededPreferences)

        withExtendedLifetime(ddm) {}
    }
}

/// A Dana-like pump double: the attach boundary calls `syncDeliveryLimits`, and this answers once on
/// a private Bluetooth queue — off the pump's processQueue — so the test exercises the real forward
/// into `handleSyncedDeliveryLimits` and the queue hop it performs before persisting and notifying.
private final class OffQueueDanaPump: PumpManagerUI {
    private let reported: DeliveryLimits
    private let bleQueue = DispatchQueue(label: "fake.dana.ble")
    private let lock = NSLock()
    private var calls = 0
    private var sent: DeliveryLimits?

    var syncCallCount: Int { lock.withLock { calls } }
    var sentLimits: DeliveryLimits? { lock.withLock { sent } }

    init(reported: DeliveryLimits) {
        self.reported = reported
    }

    init?(rawState _: RawStateValue) { nil }

    func syncDeliveryLimits(limits deliveryLimits: DeliveryLimits, completion: @escaping (Result<DeliveryLimits, Error>) -> Void) {
        lock.withLock {
            calls += 1
            sent = deliveryLimits
        }
        bleQueue.async { completion(.success(self.reported)) }
    }

    // MARK: Unused conformance

    weak var pumpManagerDelegate: PumpManagerDelegate?
    var pluginIdentifier: String { "OffQueueDanaPump" }
    var localizedTitle: String { "Off-Queue Dana" }
    var rawState: RawStateValue { [:] }
    var isOnboarded: Bool { true }
    var inSignalLoss: Bool { false }
    var isInoperable: Bool { false }
    var debugDescription: String { "OffQueueDanaPump" }
    var smallImage: UIImage? { nil }
    var pumpStatusHighlight: PumpStatusHighlight? { nil }
    var pumpLifecycleProgress: DeviceLifecycleProgress? { nil }
    var pumpStatusBadge: DeviceStatusBadge? { nil }

    var supportedBasalRates: [Double] { [0.0, 0.05] }
    var supportedBolusVolumes: [Double] { [0.05] }
    var supportedMaximumBolusVolumes: [Double] { [30.0] }
    var maximumBasalScheduleEntryCount: Int { 24 }
    var minimumBasalScheduleEntryDuration: TimeInterval { 1800 }
    var pumpRecordsBasalProfileStartEvents: Bool { false }
    var pumpReservoirCapacity: Double { 300 }
    var lastSync: Date? { nil }
    var status: PumpManagerStatus {
        PumpManagerStatus(
            timeZone: .current,
            device: HKDevice.local(),
            pumpBatteryChargeRemaining: nil,
            basalDeliveryState: nil,
            bolusState: .noBolus,
            insulinType: nil
        )
    }

    static var onboardingMaximumBasalScheduleEntryCount: Int { 24 }
    static var onboardingSupportedBasalRates: [Double] { [0.05] }
    static var onboardingSupportedBolusVolumes: [Double] { [0.05] }
    static var onboardingSupportedMaximumBolusVolumes: [Double] { [30.0] }
    static var onboardingImage: UIImage? { nil }

    func addStatusObserver(_: PumpManagerStatusObserver, queue _: DispatchQueue) {}
    func removeStatusObserver(_: PumpManagerStatusObserver) {}
    func ensureCurrentPumpData(completion: ((Date?) -> Void)?) { completion?(nil) }
    func setMustProvideBLEHeartbeat(_: Bool) {}
    func createBolusProgressReporter(reportingOn _: DispatchQueue) -> DoseProgressReporter? { nil }
    func estimatedDuration(toBolus _: Double) -> TimeInterval { 0 }
    func enactBolus(doseId _: UUID, units _: Double, activationType _: BolusActivationType, completion: @escaping (PumpManagerError?) -> Void) { completion(nil) }
    func cancelBolus(completion: @escaping (PumpManagerResult<DoseEntry?>) -> Void) { completion(.success(nil)) }
    func enactTempBasal(doseId _: UUID, unitsPerHour _: Double, for _: TimeInterval, completion: @escaping (PumpManagerError?) -> Void) { completion(nil) }
    func suspendDelivery(completion: @escaping (Error?) -> Void) { completion(nil) }
    func resumeDelivery(completion: @escaping (Error?) -> Void) { completion(nil) }
    func syncBasalRateSchedule(items _: [RepeatingScheduleValue<Double>], completion: @escaping (Result<BasalRateSchedule, Error>) -> Void) {}
    func acknowledgeAlert(alertIdentifier _: Alert.AlertIdentifier) async throws {}
    func getSoundBaseURL() -> URL? { nil }
    func getSounds() -> [Alert.Sound] { [] }

    static func setupViewController(
        initialSettings _: PumpManagerSetupSettings,
        bluetoothProvider _: BluetoothProvider,
        colorPalette _: LoopUIColorPalette,
        allowDebugFeatures _: Bool,
        prefersToSkipUserInteraction _: Bool,
        allowedInsulinTypes _: [InsulinType]
    ) -> SetupUIResult<PumpManagerViewController, PumpManagerUI> {
        fatalError("unused")
    }

    func settingsViewController(
        bluetoothProvider _: BluetoothProvider,
        colorPalette _: LoopUIColorPalette,
        allowDebugFeatures _: Bool,
        allowedInsulinTypes _: [InsulinType]
    ) -> PumpManagerViewController {
        fatalError("unused")
    }

    func deliveryUncertaintyRecoveryViewController(
        colorPalette _: LoopUIColorPalette,
        allowDebugFeatures _: Bool
    ) -> (UIViewController & CompletionNotifying) {
        fatalError("unused")
    }

    func hudProvider(bluetoothProvider _: BluetoothProvider, colorPalette _: LoopUIColorPalette, allowedInsulinTypes _: [InsulinType]) -> HUDProvider? { nil }
    static func createHUDView(rawValue _: HUDProvider.HUDViewRawState) -> BaseHUDView? { nil }
}
