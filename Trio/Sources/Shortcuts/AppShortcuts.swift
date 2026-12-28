import AppIntents
import Foundation

struct AppShortcuts: AppShortcutsProvider {
    @AppShortcutsBuilder static var appShortcuts: [AppShortcut] {
//        AppShortcut(
//            intent: BolusIntent(),
//            phrases: [
//                "\(.applicationName) bolus",
//                "Enacts a \(.applicationName) Bolus"
//            ],
//            shortTitle: "Enact Bolus",
//            systemImageName: "drop.circle"
//        )
        AppShortcut(
            intent: ApplyTempPresetIntent(),
            phrases: [
                "Activate \(.applicationName) temporary target ?",
                "\(.applicationName) apply a temporary target"
            ],
            shortTitle: "Activate TT preset",
            systemImageName: "arrow.up.circle.badge.clock"
        )
        AppShortcut(
            intent: ScheduleTempPresetIntent(),
            phrases: [
                "Schedule \(.applicationName) temporary target preset",
                "\(.applicationName) schedule a temporary target preset"
            ],
            shortTitle: "Schedule TT Preset",
            systemImageName: "calendar.badge.clock"
        )
        // ListStateIntent, RestartLiveActivityIntent and ScheduleCustomTempTargetIntent
        // are still AppIntents and remain available in the Shortcuts app's action
        // picker — they're just not promoted to Trio's gallery section, so we stay
        // under Apple's 10-AppShortcut-per-app limit. "Schedule TT Preset" and
        // "Create TT" remain promoted.
        AppShortcut(
            intent: AddCarbPresetIntent(),
            phrases: [
                "Add carbs in \(.applicationName)",
                "\(.applicationName) allows to add carbs"
            ],
            shortTitle: "Add Carbs",
            systemImageName: "fork.knife.circle"
        )
        AppShortcut(
            intent: ApplyOverridePresetIntent(),
            phrases: [
                "Activate \(.applicationName) override",
                "Activates an available \(.applicationName) override"
            ],
            shortTitle: "Activate Override",
            systemImageName: "clock.arrow.2.circlepath"
        )
        AppShortcut(
            intent: CancelOverrideIntent(),
            phrases: [
                "Cancel \(.applicationName) override",
                "Cancels an active \(.applicationName) override"
            ],
            shortTitle: "Cancel Override",
            systemImageName: "xmark.square.fill"
        )
        AppShortcut(
            intent: CancelTempPresetIntent(),
            phrases: [
                "Cancel \(.applicationName) Temp Target",
                "Cancels an active \(.applicationName) Temp Target"
            ],
            shortTitle: "Cancel TT",
            systemImageName: "xmark.square"
        )
        AppShortcut(
            intent: ApplyProfileIntent(),
            phrases: [
                "Activate \(.applicationName) profile",
                "Activates a \(.applicationName) profile for a limited time"
            ],
            shortTitle: "Activate Profile",
            systemImageName: "person.crop.circle.badge.checkmark"
        )
        AppShortcut(
            intent: ScheduleProfileOnceIntent(),
            phrases: [
                "Schedule \(.applicationName) profile",
                "Schedules a \(.applicationName) profile to activate at a chosen time for a limited duration"
            ],
            shortTitle: "Schedule Profile",
            systemImageName: "calendar.badge.clock"
        )
        AppShortcut(
            intent: CreateCustomTempTargetIntent(),
            phrases: [
                "Create a \(.applicationName) Temporary Target",
                "\(.applicationName) create temporary target"
            ],
            shortTitle: "Create TT",
            systemImageName: "scope"
        )
//        AppShortcut(
//            intent: ScheduleCustomTempTargetIntent(),
//            phrases: [
//                "Schedule a custom \(.applicationName) Temporary Target",
//                "\(.applicationName) schedule custom temporary target"
//            ],
//            shortTitle: "Schedule TT",
//            systemImageName: "calendar.badge.plus"
//        )
        AppShortcut(
            intent: OpenTreatmentsIntent(),
            phrases: [
                "Open treatments in \(.applicationName)",
                "\(.applicationName) open treatments"
            ],
            shortTitle: "Open Treatments",
            systemImageName: "plus.circle.fill"
        )
    }
}
