import Combine
import Foundation
import LoopKit
import LoopKitUI

extension NightscoutConfig {
    final class Provider: BaseProvider, NightscoutConfigProvider {
        private let processQueue = DispatchQueue(label: "NightscoutConfigProvider.processQueue")
        @Injected() private var broadcaster: Broadcaster!
        @Injected() private var settingsManager: SettingsManager!

        func checkConnection(url: URL, secret: String?) -> AnyPublisher<Void, Error> {
            NightscoutAPI(url: url, secret: secret).checkConnection()
        }

        func getPumpSettings() -> PumpSettings {
            storage.retrieve(OpenAPS.Settings.settings, as: PumpSettings.self)
                ?? PumpSettings(from: OpenAPS.defaults(for: OpenAPS.Settings.settings))
                ?? PumpSettings(insulinActionCurve: 10.0, maxBolus: 10, maxBasal: 2)
        }

        func savePumpSettings(settings: PumpSettings) -> AnyPublisher<Void, Error> {
            func save(_ settings: PumpSettings) {
                storage.save(settings, as: OpenAPS.Settings.settings)
                processQueue.async {
                    self.broadcaster.notify(PumpSettingsObserver.self, on: self.processQueue) {
                        $0.pumpSettingsDidChange(settings)
                    }
                }
            }

            guard let pump = deviceManager?.pumpManager else {
                save(settings)
                return Just(()).setFailureType(to: Error.self).eraseToAnyPublisher()
            }
            let concentration = settingsManager.settings.insulinConcentration
            let limits = DeliveryLimitsResolver.pumpVolumeLimits(from: settings, concentration: concentration)
            return Future { promise in
                self.processQueue.async {
                    pump.syncDeliveryLimits(limits: limits) { result in
                        switch result {
                        case let .success(actual):
                            // Store the limits the pumpManager reports back as U100 caps.
                            // Example: Dana pumps don't allow to set these limits, only to fetch them,
                            // and return pump-volume numbers that must be scaled by concentration.
                            save(DeliveryLimitsResolver.u100Settings(
                                fromReported: actual,
                                requested: settings,
                                concentration: concentration
                            ))
                            promise(.success(()))
                        case let .failure(error):
                            promise(.failure(error))
                        }
                    }
                }
            }.eraseToAnyPublisher()
        }
    }
}
