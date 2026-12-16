<img img src="taiCircledNoBackground.png" width="300">

# **T**rio **a**uto**I**SF fork aka *Tai*

## Introduction of Trio

Trio - an automated insulin delivery system for iOS based on the OpenAPS algorithm with [adaptations for Trio](https://github.com/nightscout/trio-oref).

The project started as Ivan Valkou's [FreeAPS X](https://github.com/ivalkou/freeaps) implementation of the [OpenAPS algorithm](https://github.com/openaps/oref0) for iPhone, and was later forked and rebranded as iAPS. The project has since seen substantial contributions from many developers, leading to a range of new features and enhancements.

Following the release of iAPS version 3.0.0, due to differing views on development, open source, and peer review, there was a significant shift in the project's direction. This led to the separation from the [Artificial-Pancreas/iAPS](https://github.com/Artificial-Pancreas/iAPS) repository, and the birth of [Trio](https://github.com/nightscout/Trio.git) as a distinct entity. 

## What is autoISF?
The vast majority of the autoISF design and development effort was done by [ga-zelle](https://github.com/ga-zelle) with support from
  [swissalpine](https://github.com/swissalpine), [claudi](https://github.com/lutzlukesch),
  [BerNie](https://github.com/bherpichb), [mountrcg](https://github.com/mountrcg),
  [Bjr](https://github.com/blaqone) and [Tobias](https://github.com/T-o-b-i-a-s).

autoISF adds more power to the oref1 algorithm used in Trio by adjusting the insulin sensitivity based on different scenarios (e.g. high BG,
accelerating/decelerating BG, BG plateau). autoISF has many different settings to fine-tune these adjustments.
However, it is important to start with well-tested basal rate and settings for insulin sensitivity and carb ratios.

*Tai* is based on dev from the original [Trio repo](https://github.com/nightscout/trio) and includes the implementation of [autoISF by ga-zelle](https://github.com/T-o-b-i-a-s/AndroidAPS) for AAPS and some other extra features.

autoISF is off by default.

autoISF adjusts ISF depending on 4 different effects in glucose behaviour that autoISF checks and reacts to:
* acce_ISF is a factor derived from acceleration of glucose levels
* bg_ISF is a factor derived from the deviation of glucose from target
* pp_ISF are factors derived from glucose rise, 5min, 10min and 45min deltas
* dura_ISF is a factor derived from glucose being stuck at high levels

![Bildschirmfoto 2025-01-31 um 13 40 11](https://github.com/user-attachments/assets/dfb4d0b8-b0bc-491d-b391-7e6f645ead0b)

# Update v0.8.2

## SwiftOref Algorithm Port

Tai ships the **SwiftOref** port from upstream Trio, adapted for Tai. The classic JavaScript oref engine is still available and selectable from *Settings > Algorithm > Advanced*:

* **Use Swift Oref** — switch the active algorithm between JS oref and the Swift port.
* **Compare Swift vs JS Algorithm** — run both algorithms in parallel on the same inputs each loop, log paired timings and any value differences. The collected runs are reviewable under *Algo Compare Analysis*.

You are encouraged to enable Swift Oref together with Compare Swift vs JS, run it for about one pod's worth of data, then send me your logs. The two engines can differ by 1–2 of the smallest basal/bolus increments your pump supports (rounding-only divergence — both end up at the same dosing intent). The extensive comparison logging and persistence is dev-only and will be removed once the port is considered stable.

<img src="swift-oref-toggle.png" width="300">

## autoISF Overrides

Every relevant autoISF parameter can now be carried by a regular **Override**, not just the standard Trio fields (percentage, target, SMB, duration). The override form exposes the full autoISF surface, including:

* `iobThresholdPercent`
* Enable BG acceleration (`enableBGacceleration`)
* All weights: higher-/lower-ISF range, post-meal, BG-accel, BG-brake, DuraISF
* `autoISFmin` / `autoISFmax`
* SMB delivery ratio (and its BG-range / min / max variants)

A single override preset can therefore carry a complete autoISF configuration — e.g. an "exercise" preset that loosens `autoISFmax` and disables BG acceleration, separate from your default profile.

| Overrides tab | Override form (autoISF section) |
| --- | --- |
| <img src="overrides-tab.png" width="300"> | <img src="override-autoisf.png" width="300"> |

## Profiles & Schedules

**Profiles** let you create named copies of your *full* therapy + algorithm settings (not just the override-style subset). Creating a profile starts from the currently active configuration, applies a therapy-percentage adjustment, and then lets you tweak individual settings on top.

Profiles can be:

* **Activated manually**, either *indefinitely* (in which case the basal profile is written to the pump) or *temporarily* (basal stays on the pump, profile reverts when the window ends).
* **Scheduled** — one-shot or repeating (daily / weekly / monthly). Scheduled activations are always temporary; the profile reverts after the configured duration.

| Profiles tab | Schedules |
| --- | --- |
| <img src="profiles.png" width="300"> | <img src="schedules.png" width="300"> |

## Shortcuts

* **Activate / schedule profile** intents — drive the Profile system from Apple Shortcuts and automations.
* **Apply Temp Target preset** intent with an optional scheduled start. Use this for pre-emptive lows: e.g. an automation that fires daily at 02:00, checks whether your "MorningRun" alarm is set for that day, and if so activates your pre-exercise TT preset 90 minutes before the alarm. You just set the wake-up alarm; the TT is queued automatically.

<img src="shortcut-trekking.png" width="300">

## UI Extras

* **Dynamic glucose colors** on the main chart — gradient by range instead of flat colors.
* **Bars for bolus and carbs** — replaces the default circles/triangles with vertical bars; toggle in *Settings > User Interface*. Plus per-bolus label thresholds to keep small SMBs from cluttering the chart.
* **Show Glucose Peaks** highlights peaks on the chart.

| Main chart (dynamic colors + bars) | User Interface settings |
| --- | --- |
| <img src="main-chart.png" width="300"> | <img src="user-interface.png" width="300"> |

# Other features from earlier releases

## Insulin Concentrations

Tai can handle dosing of insulin in the following concentrations:
* standard insulin U100 - 100 IU per ml
* high concentration insulin U200 - 200 IU per ml
* diluted insulins
  * U50 - 50 IU per ml
  * U10 - 10 IU per ml

| Concentrations | diluted | concentrated |
| --- | --- | --- |
| <img src="U-concentrations.png" width = "300"> | <img src="U50.png" width = "300"> | <img src="U200.png" width = "300"> |

 The pump and the pump drivers always assume standard U100 insulin and are basing all their calculations of IU delivered on that assumption. Introducing different concentration to Tai means, that the app does all the very simple calculations to ensure the proper use of Insulin Units independant of the concentration of the insulin in the pump. So for delivering 1 IU of (a) U50, the pumpdriver will get the information delivering double the volume of liquid, compared to 1 IU of (b) U100 insulin. However if one would look into the pump itself it would acount 2 IU in case (a) and 1 IU for case (b). The UI in Tai would of course account for 1 IU in both cases!

 ### Benefit

 Independant of concentration of insulin used, all therapy parameters and the statistics re. insulin usage are always the same accross different insulin concentrations.

 ### Considerations & Precautions

 Insulin concentration is not only changing the volume of liquid delivered by the pump for a set amount of IU but it also changes the possible pump incremnts in IU. So with a U10 insulin in a dash pod the smallest bolus or increment can be 0.005 IU, whereas for U200 insulin in the same pump it would be 0.1 IU. So increment is a combination of concentration and pump specific bolus/basal increment.
 As a result I decided if you want to change the concentration of your insulin, you first need to delete your current pump. Insulin can only be changed with a reservoir refill or a pod change. That is nothing I can reliably check pump driver independant in the app. Also the the pump natural increments only get set and updated when adding the pump. Therefore I apllied the stricter rule to only be able to set the concentration when no pump is added. So once you set the concentration and add your pump, the increments for bolus and basal delivery will be set and also be available in your basal profile, pump limits, max IOB etc.

 ### Configuration

 I have moved all insulin related settings to the pump (Settings > Devices > Insulin Pump & Concentration). This includes settings for DIA and insulin peak times. Those are essentialy parameters of your insulin and not of your therapy (debateable).
 
 <img src="insulin-settings.png" width = "300">

There are some hints and warnings in Tai that guide you to change some increment related settings if you change insulin concentration. E.g. if you switch to a higher concentrated insulin your current basal profile might need adjustment as basal increment supported now increased.

<img src="basal-rates.png" width = "300">

## AIMI B30
Another new feature is an enhanced EatingSoon TT on steroids. It is derived from AAPS AIMI branch and is called B30 (as in basal 30 minutes).
B30 enables an increased basal rate after an EatingSoon TT and a manual bolus. The theory is to saturate the infusion site slowly & consistently with insulin to increase insulin absorption for SMB's following a meal with no carb counting. This of course makes no sense for users striving to go Full Closed Loop (FCL) with autoISF. But for those of you like me, who cannot use Lyumjev or FIASP this is a feature that might speed up your normal insulin and help you to not care about carb counting, using some pre-meal insulin and let autoISF handle the rest.

To use it, it needs 2 conditions besides setting all preferences:
* Setting a TT with a specific adjustable target level.
* A bolus above a specified level, which results in a drastically increased Temp Basal Rate for a short time. If one cancels the TT, also the TBR will cease.

## Ketoacidosis protection
Ketoacidosis protection will apply a small configurable TempBasalRate always or if certain conditions arise instead of a Zero temp! The feature exists because in special cases a person could get ketoacidosis from 0% TBR. The idea is derived from sport. There could be problems when a basal rate of 0% ran for several hours. Muscles in particular could shut off.

This feature enables a small safety TBR to reduce the ketoacidosis risk. Without the Variable Protection Strategy that safety TBR is always applied. The idea behind the variable protection strategy is that the safety TBR is only applied if sum of basal-IOB and bolus-IOB falls negatively below the value of the current basal rate and that current isulin activity is below 0.

## Exercise Modes & Advanced TT's
Exercise Mode with high/low TT can be combined with autoISF. The ratio from the TT, calculated with the Half Basal Exercise target, will be adjusted with the strongest (>1) or weakest (<1) ISF-Ratio from autoISF. This can be substantial. I myself prefer to disable autoISF adjustments while exercising, relying on the TT Ratio, by setting `Exercise toggles all autoISF adjustments off` to on.

Trio has implemented the excercise targets with configurable half basal exercise target variable and a specific desired insulin ratio. This requires highTTraisesSens and lowTTlowersSens setting. You first define at which TT level you want to be. Frome this the available insulin percentages are derived:
* with a TT above 100mg/dL you can only have a insulin percentage below 100% (more sensitive to insulin while exercising)
* If you don't have the setting exercise mode or highTTraisesSens enabled, you will not be able to specify an insulin percentage below 100% with a high TT.
* with a TT below 100 mg/dL you can have an Insulin ratio above 100% (less sensitive to insulin) but less than what your autosens_max setting defines. E.g. if you have autosens_max = 2, that means your increased insulin percentage can be max. 200%.
* If you have lowTTlowersSens disabled or you have autosens_max=1, you cannot specify a percentage >100% for low TTs.

If you do have the appropriate settings, you can chose an insulin ratio with the slider for the TT you have set and the half basal exercise target will be calculated and set in background for the time the TT is active.

## Fix CSF in oref Carb-Related Modelling

In oref, the Carb Sensitivity Factor (CSF) is derived at runtime as `ISF / CR`. When autoISF is active however, the running ISF (`sens`) fluctuates constantly in response to short-term glucose dynamics — acceleration, deviation from target, post-prandial patterns. Using that volatile value to compute CSF caused carb impact (CI) calculations to drift erratically, undermining the very carb absorption modelling that drives SMB and UAM decisions.

The fix anchors CSF to `profile.isf` — the stable, user-configured profile value — rather than the transiently adjusted `sens`. This is controlled by the **Use Profile CSF** setting: when enabled, `csf = profile.isf / profile.carb_ratio`, keeping the carb model consistent regardless of what autoISF is doing to ISF at any given moment. To preserve correct insulin dosing, the CR is then adjusted separately by the current `sensitivityRatio`, so the dynamic response to autosens and TT corrections still flows through — just no longer via a destabilised CSF. This dynamic CR behaviour is available under **Algorithm > Additionals**.

To help users set up a meaningful CR profile in the first place, Tai provides the ability to define a **CSF profile** — ideally a single stable value — from which the CR profile can be derived using the relationship `CR = ISF / CSF`.

## Glucose Smoothing & Unscented Kalman Filter (UKF)

Tai supports **glucose smoothing** to reduce the impact of noisy or erratic CGM readings on algorithm decisions. Raw CGM data can contain short-term spikes and dips that do not reflect actual blood glucose changes, and without smoothing these artefacts can cause unnecessary insulin adjustments.

In addition to standard smoothing, Tai offers an **Unscented Kalman Filter (UKF)** as an advanced smoothing algorithm, based on the work by Matthieu Debordes in the [AAPS Tsunami plugin](https://github.com/piecycle/tsunami). The UKF is a probabilistic state-estimation technique that models both the underlying glucose trend and the uncertainty in each sensor reading. Compared to exponential smoothing, UKF adapts more intelligently to genuine glucose dynamics: it reacts quickly to real trend changes while remaining robust against brief sensor noise. The result is a cleaner glucose signal that gives the autoISF algorithm — and especially its acceleration-based `acce_ISF` component — a more reliable basis for its adjustments, reducing over-correction from transient sensor artefacts.

## Garmin Watchface & Datafield Support

Tai includes native support for Garmin devices through a companion watchface and datafield. The watchface displays current glucose values, trend arrows, IOB, COB, and loop status directly on your Garmin watch. The datafield can be added to activity profiles, allowing you to monitor your glucose and insulin data during workouts without switching screens.

Communication between Tai and the Garmin device is established via Garmin Connect IQ, after that all comms is directly between Tai and device - 100% offline functionality. Due to this offline capability, watchface and datafield settings are configured directly in Tai rather than through Garmin Connect.
Both watchface and datafield are available through the [Garmin Connect IQ Store](https://apps.garmin.com/de-DE/developer/eae8d754-7a90-4cc7-85f1-95d12ea93490/apps).

| | Original | Swissalpine |
|---|---|---|
| **Watchface** | <img src="Original-WF.png" width="200"> ⭐ recommended | <img src="Swissalpine-WF.png" width="200"> |
| **Datafield** | <img src="Original-DF.png" width="200"> | <img src="Swissalpine-DF.png" width="200"> ⭐ recommended |

# Installation

In Terminal, `cd` to the folder where you want your download to reside, change `<branch>` in the command below to the branch you want to download (ie. `dev`), and press `return`.

```
git clone --branch=dev --recurse-submodules https://github.com/mountrcg/Tai.git && cd Tai
```

Create a ConfigOverride.xcconfig file that contains your Apple Developer ID (something like `123A4BCDE5`). This will automate signing of the build targets in Xcode:

Copy the command below, and replace `xxxxxxxxxx` by your Apple Developer ID before running the command in Terminal.

```
echo 'DEVELOPER_TEAM = xxxxxxxxxx' > ConfigOverride.xcconfig
```

Then launch Xcode and build the Tai app:
```
xed .
```

## To build directly in GitHub, without using Xcode:

**Instructions**:

For main branch:
* https://github.com/mountrcg/Tai/blob/main/fastlane/testflight.md

For dev branch:
* https://github.com/mountrcg/Tai/blob/dev/fastlane/testflight.md

Instructions in greater detail:
* https://triodocs.org/install/build/browser/browser-build-overview/


## Please understand that Trio with autoISF aka Tai:
- is an open-source system developed by enthusiasts and for use at your own risk
- for <img src="Trio/Resources/Assets.xcassets/app_icon_images/catWithPodWhiteBG.imageset/catWithPodWhiteBG.png"
     alt="cat"
	 width=200
	 /> only
- and not CE or FDA approved for therapy.

Trio is not an approved medical device. It has not been cleared or approved by the FDA, carries no CE mark, and has not been reviewed by any other regulator.

Trio is shared as source code that you build and run yourself. The choice to use it, and the risk and liability that come with it, are yours.

- **Insulin needs care.** Wrong settings, hardware problems, lost connections, or software bugs can lead to too much or too little insulin. That can cause severe lows or diabetic ketoacidosis (DKA), and can be life-threatening. Always keep a way to check your glucose and give insulin manually, and know how to go back to manual therapy.
- **Not medical advice.** Talk with your diabetes care team before changing therapy settings, and keep them in the loop.
- **No warranty.** Trio is provided "as is", and the people who build it are not liable for harm arising from its use. See the AGPL-3.0 license for details.

### No affiliation or endorsement

Trio works with pumps, CGMs, and services through open source drivers written by the community. It is not affiliated with or endorsed by the companies behind those devices and services, including Dexcom, Medtronic (MiniMed), Insulet (Omnipod), Abbott (FreeStyle Libre), Roche (Accu-Chek), Senseonics (Eversense), SOOIL (Dana), Medtrum (Nano), Syai, Tandem (Mobi), Garmin, Apple, Tidepool, and the makers of RileyLink, OrangeLink, MiaoMiao, and Bubble devices. Their names and trademarks belong to them and are used here only to say which hardware a driver supports. Using Trio may void a device's warranty, and these companies cannot help with Trio questions.

## autoISF Support & Documentation
* Please visit ga-zelle’s repository [GitHub - ga-zelle/autoISF](https://github.com/ga-zelle/autoISF/tree/A3.2.0.4_ai3.0.1).
  The [**Quick Guide (bzw. Kurzanleitung)**](https://github.com/ga-zelle/autoISF/blob/A3.2.0.4_ai3.0.1/autoISF3.0.1_Quick_Guide.pdf) provides an overview of autoISF and its features. All of this is applicable for Tai as the core Algorithm is 100% identical.

Most of the changes for *autoISF* are made in oref code of OpenAPS, which is minimized in Tai. So it is not really readable in Xcode, therefore refer to my [oref0-repository](https://github.com/mountrcg/oref0).

Not a lot of support on top of Trio. Tai is for enthusiast willing also to go the extra technical mile, visit [FCL & autoISF Discord](https://discord.gg/KUa8Nf2eeU)

## Trio Documentation

... can be found in the original [READ.me for Trio](https://github.com/nightscout/Trio/blob/main/README.md)

## License

Trio is licensed under the **GNU Affero General Public License v3.0 or later (AGPL-3.0-or-later)**. The full text is in [`LICENSE.txt`](LICENSE.txt). Copyright, the retained MIT notice from Trio's FreeAPS X heritage, and third-party terms are in [`NOTICE.md`](NOTICE.md).

In short, and without replacing the license itself:

- You may use, study, modify, and share Trio.
- If you distribute Trio or a modified version, you must release your source under the same license and keep the copyright and license notices intact.
- If you run a modified version as a network service that other people interact with, AGPL section 13 requires you to offer those users the corresponding source of your version.
- There is no warranty. See [Please understand that Trio is](#please-understand-that-trio-with-autoisf-aka-tai).

Releases published before this license change remain available under the MIT license; everything from this point on is AGPL-3.0-or-later.

The pump drivers, CGM drivers, service integrations, and algorithm packages that Trio builds against are separate projects included as git submodules, each under its own license (mostly MIT, BSD 2-Clause for TidepoolService). They are not covered by Trio's license. Bundled alarm sounds and voice alerts are covered by [`ACKNOWLEDGEMENTS.md`](ACKNOWLEDGEMENTS.md).
