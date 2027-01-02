# Pump-relevant insulin parameters — concentration treatment & pre-pump gating

Extracted from: `BOOST-WP0-FINDINGS.md` (EV1, EV2), `BOOST-ARCHITECTURE.md` (Q6.3.2, Q8.1,
D7/X1, D8/X2), `BOOST-WP4-SPEC.md` (§3 BoostQuantizer, §4 envelope, §8 BoostEnactGuard gate #2,
§13.6 enactment bridge). Pins: `T` = myTai/dev @ `ef2358121e`, `H` = feat/boost-wp3 @ `894d649cf1`.

Purpose: what Tai does **today** with pump-relevant insulin parameters under insulin concentration
`c` (U100 = 1, U50 = 0.5, U200 = 2), what the Boost architecture requires as the guard before
anything reaches the pump, and the minimal hotfix surface for Tai.

---

## 1. Notation and domains

- `M` = stored `pumpSettings.maxBolus`; `B` = stored `pumpSettings.maxBasal` — both applied inside
  Tai as **U100-equivalent** caps.
- `c` = `pumpSettings.insulinConcentration / 100`.
- A U100 amount `U` (or rate `R`) becomes **pump volume** `V = U / c` (rate `R / c`) only at the
  enactment edge (`T:APSManager.swift:463–475` for rates, bolus counterpart ends `:460`).
- **Algorithm domain = U100 domain** (inputs, caps, safety envelope, decisions).
  **Pump domain = pump volume** (what `PumpManager` round/limit functions and the kit speak).
- Conversion only at the pump edge, always **toward less insulin** (floor, never up, never round up).
- No pump kit knows about concentration: `grep -i concentration` over all kit sources finds only
  `HKUnit` helpers. Every limit Tai hands to a kit is read by the kit as **pump volume**.

---

## 2. What is broken in Tai today (the gap to hotfix)

### 2.1 `maxBolus` / `maxBasal` are U100 caps that the pump reads as volume (EV1)

Tai applies `M` and `B` app-side as U100 caps, then hands the **same numbers, unconverted**, to
the pump manager as `DeliveryLimits`:

- sent raw: `T:Trio/Sources/APS/DeviceDataManager.swift:125–132`; also
  `GeneralSettings/UnitsLimitsSettingsProvider.swift:35–41`,
  `PumpConfig/PumpConfigProvider.swift:45`, `NightscoutConfig/NightscoutConfigProvider.swift:37`
  — no `÷ c` anywhere on that path.
- read back: only settings-save paths store what the kit returns
  (`UnitsLimitsSettingsProvider.swift:42–57`, `PumpConfigProvider.swift:57–59`); the
  pump-manager attach path `DeviceDataManager.swift:132–136` **discards** the return value.
- **Dana** ignores the input and returns the **pump's own** max basal/bolus; a settings save
  therefore stores pump-volume numbers as `M`/`B`
  (`DanaKitPumpManager.swift:1230–1290`, specifically `:1284–1288`).
- Omnipod, Minimed, Tandem, Medtrum, MockKit echo/write the input as given.

App-side cap sites (all treat `M`/`B` as U100):

| Site | What Tai does | Evidence |
|---|---|---|
| `roundBolus` (bolus calculator, Shortcuts, NS) | rounds U100 amount down to `bolusIncrement`, then `min(result, M)` | `T:APSManager.swift:708–716`, `Helpers/Decimal+Extensions.swift:49–70` (`min(result, maxBolus)` at `:69–70`), callers `BolusCalculationManager.swift:456`, `TreatmentsStateModel.swift:491,506`, `BolusIntentRequest.swift:25,43` |
| Manual temp basal | `safeRate = min(rate, B)` on the U100 rate, **then** `÷ c` | `T:APSManager.swift:817–819` |
| oref profile | `profile.maxBasal = pumpSettings.maxBasal` (U100) | `OpenAPSSwift/Profile/ProfileGenerator.swift:176` |
| MDT buggy-TBR filter | compares in pump volume (`maxBasal / concentration`) | `DeviceDataManager.swift:592–600` |

### 2.2 Limit semantics and the concentration direction — `min(M, M·c)` is NOT the rule

Insulin direction: `V = U / c`. **Diluted insulin needs MORE pump volume for the same insulin
dose** — U50 (c = 0.5): a 10 U dose is 20 pump volume; U200 (c = 2): a 10 U dose is 5 pump
volume. (Source re-check 2026-01-02: EV1's algebra `U ≤ min(M, M·c)` is correct for today's
raw-send defect — the pump holds the raw `M` as pump volume — but EV1 then tells Boost to adopt
that bound as the envelope rule. Adopting it caps a diluted-insulin user at `M·c`, half the
intended dose at U50. Owner correction 2026-01-02 (Robert): cap at `M`; fix the boundary by
sending `M / c`.)

`M` = `pumpSettings.maxBolus` and `B` = `pumpSettings.maxBasal` are the user's **insulin-unit
caps** (UI: `.internationalUnit` / `.internationalUnitsPerHour`); Tai applies them as
U100-equivalent caps (`min(result, M)`, `min(rate, B)`), which is the intended meaning: a dose
up to `M` U (rate up to `B` U/h) is allowed.

Where the mismatch bites: `DeliveryLimits` are read by every kit as **pump volume**, but Tai
sends the raw `M`/`B`:

| c | What the raw send configures | Failure |
|---|---|---|
| c < 1 (U50) | pump told "max 10" = 10 pump volume = **5 U insulin** | a bolus Tai's cap allows (U = 10 U → pump volume 20) exceeds the pump's 10-volume limit → an enforcing pump **refuses a dose the user's setting should allow**. Dilution needs more volume; the limit was not converted, so therapy is capped/blocked at half the intended dose |
| c = 1 | both agree | — |
| c > 1 (U200) | pump limit 10 volume = **20 U insulin** | looser than Tai's 10 U app cap — only the app cap keeps it at 10 U |

**Correct rule — convert the limit at the boundary so the pump enforces the same insulin-unit
cap Tai does:**

- send `DeliveryLimits(maximumBolus: M / c)` and `maximumBasalRate: B / c` (pump volume):
  `V ≤ M / c  ⇔  V · c ≤ M  ⇔  U ≤ M`;
- effective cap = **`M`** (bolus) and **`B`** (basal, plus the oref `maxSafeBasal` bound) — the
  user's insulin-unit cap, **not** `min(M, M·c)`. Using `min(M, M·c)` at c < 1 halves the user's
  max bolus (10 → 5 U at U50) and caps a dose that goes through in a properly configured
  setting — the dangerous direction. Fix the boundary conversion (X1), never lower the app cap.

Read-back: a kit that returns its own pump-volume limits (Dana) must be stored back as `× c`
into the U100 `M`/`B`, or kept under a separate pump-volume name.

Basal is the same shape. A temp rate is a temp basal order; **the pump may not enforce a temp
limit at all**:

| Kit | Bolus above limit | Temp above limit | Evidence |
|---|---|---|---|
| Omnipod | refused by kit (`.configuration(invalidSetting)`) | **only logged** (loopandlearn #85 workaround) | `OmniPumpManager.swift:2729–2732`, `:2876–2883` |
| Minimed | pump firmware | pump firmware | `MinimedPumpManager.swift:1496–1520` |
| Tandem | pump firmware + kit validation | pump firmware + kit validation | `TandemPumpManager.swift:861–866`, `:1914–1975` |
| Dana | pump firmware against pump's own limit (`bolusMaxViolation`) | pump firmware | `DanaPumpManagerError.swift:2–14`; `DanaKitPumpManager.swift:403–412` |
| Medtrum | **none in kit** (`enactBolus`/`enactTempBasal` check no limit) | **none** | `MedtrumPumpManager.swift:374–424` |
| MockKit | none | none | `MockPumpManager.swift:456–514`, `:520–574` |

**Rule (Boost Q8.1, applies to every kit):**

- **Bolus:** cap at `M` U (U100, the user's insulin-unit cap); the pump volume limit syncs as
  `M / c` (V ≤ M/c ⇔ U ≤ M).
- **Basal:** `R ≤ min(B, maxSafeBasal)` U100 (oref's `maxSafeBasal`, profile `maxBasal = B`);
  pump volume limit syncs as `B / c`; never rely on the pump for a temp limit (Omnipod logs
  only; Medtrum/MockKit check nothing).

### 2.3 Grids, increments and where a scaled value gets destroyed (EV2, Q6.3.2)

- Supported basal rates handed to the algorithm are **U100-scaled**:
  `supportedBasalRates = pumpManager.supportedBasalRates.map { Decimal($0).rounded(scale: 3) * concentration }`
  (`T:APSManager.swift:703–706`).
- Increments are resolved from the pump's **smallest supported step**, scaled to U100, by
  `PumpIncrementResolver`: `bolusIncrement` = first supported bolus volume
  (`rounded(scale: 3)`) × c (`:17–30`; no reported volumes → `0.1 × c` via
  `resolveWithoutPump`); `basalIncrement` = first positive supported basal rate × c (`:36–44`);
  both are stored in `preferences`.
- **Rounding is by the minimal increment, not by a decimal scale** (corrected 2026-01-02,
  Robert: "we always fix the rounding using the minimal increment function"). The primitive is
  `Decimal.roundedToBolusIncrement(increment:maxBolus:roundingMode:)`
  (`Helpers/Decimal+Extensions.swift:49–76`; `roundedWithIncrement` = 3-dp artifact trim, then
  `(x / increment)` rounded to an integer multiple of `increment`, optional `min(·, maxBolus)`).
  The increment is the pump's **smallest** deliverable step in U100, from
  `PumpIncrementResolver`: `bolusIncrement` = first supported bolus volume
  (`rounded(scale: 3)`) × c (`PumpIncrementResolver.swift:17–30`, stored in
  `preferences.bolusIncrement` — already concentration-scaled); `basalIncrement` = first positive
  supported basal rate × c (`:36–44`). No pump: `resolveWithoutPump` → `0.1 × c`.
  Call sites in current Tai: `roundBolus` (`.down`, then `min(result, maxBolus)`,
  `APSManager.swift:709–716`); `adjustPumpedVolumeToU100` / `adjustPumpedRateToU100`
  (`× c` → `.roundedWithIncrement(increment: bolusIncrement, roundingMode: .plain)`,
  `APSManager.swift:476–488`, `PumpHistoryStorage.swift:68–99`); `APSManager.swift:888`.
- `TempBasalFunctions.roundRate` (12 significant digits, `TempBasalFunctions.swift:21–41`) is
  **not** the quantization rule — it only strips the binary noise a `Double` rate picks up
  (`0.0425 → 0.04250000000000000305 → 0.0425`). Basal quantization is the supported table:
  `roundBasal` = `nearestSupportedBasalRate` (nearest, ties up) over the U100-scaled
  `profile.supportedBasalRates`, with a cap → `flooredToSupportedBasalRate` (highest entry
  `≤ maxSafeBasal`; `TempBasalFunctions.swift:52–63`, `Decimal+Extensions.swift:116–141`);
  empty table → `rounded(scale: 5, roundingMode: .down)`.
- Fixed-scale rounding is **not** a quantization grid for a c-scaled value:
  `Decimal("0.0425").rounded(scale: 3) = 0.043` (verified with Swift `Decimal`) drops a valid U10
  step; a c-scaled value is rounded to its increment / supported table, never to decimal places.
- Enact edge: `adjustPumpedRateToConcentration` = `(rate / c).precisionRounded()`
  (`T:APSManager.swift:461–475`), then `pumpManager.roundToSupportedBasalRate` **floors** onto
  the pump's supported table (`LoopKit/DeviceManager/PumpManager.swift:278–284`); bolus volume
  the same shape (`adjustPumpedVolumeToConcentration` + `roundToSupportedBolusVolume`).
- History import: `PumpHistoryStorage.adjustPumpedRateToU100` / `adjustPumpedVolumeToU100`
  multiply by `c` and round with the **bolus** increment (`bolusIncrement`) for volumes AND
  rates (`PumpHistoryStorage.swift:68–99`); at U100 the guard skips the grid. That is the
  minimal-increment rule applied to rates — at `c ≠ 1` an imported rate rounds to the bolus
  step, not the basal step.
- **Exact round-trip criterion:** at `c ≠ 1` a U100 basal rate round-trips through history
  exactly iff the raw pump basal step is an **integer multiple of the raw first bolus volume**
  (or `c = 1`). Valid U100 rate entering a chain unchanged must leave **bit-for-bit equal as
  `Decimal`** — not `≤`, not "on grid".

Per-kit grid support at `c ≠ 1` (EV2):

- **Supported:** Omnipod (Dash, Eros) 0.05/0.05; Medtrum 300U and 200U 0.05/0.05;
  Minimed x23+ 0.025/0.025 (piecewise); MockKit `omnipod`, `medtronicX23`, and `custom` iff
  both arrays non-empty/valid and every normalized basal entry is an integer multiple of
  `v₁ > 0`.
- **Unsupported:** Minimed ≤ x22 (0.05 basal / 0.1 bolus); Dana (0.01 / 0.05); Tandem
  (0.01 / 0.05; whole-percent realization can overshoot); MockKit `medtronicX22`, `dana`, and
  every other `custom` state (empty/invalid arrays).
- Tandem/Dana **realization is percent-based**, so `pumpRate × c == decision` cannot be proven
  — they are unsupported for Active at every `c`.
- **X2 (D8, approved)** will later snapshot concentration on `PumpEventStored` and round
  imported rates to the **basal** grid, turning the unsupported rows into supported ones.
  Until then the grid check is a **runtime gate**, not a warning.

---

## 3. The gates the architecture requires before anything reaches the pump

### 3.1 Exact-identity chain (WP4 §3, Q6.3.2)

| Stage | Rule | Why `v` survives |
|---|---|---|
| Recover running temp + `B_s` | from Tai inputs through `TempBasalFunctions.roundRate` (12 significant digits — binary-noise strip only, not quantization) — **never** `rounded(toPlaces:)` | identity on grid values |
| Engine input | `V1Profile.currentBasal = Double(B_s)`, running temp likewise | core returns double unchanged |
| Engine output → Decimal | `roundRate(Decimal(double))` **before** any grid step | strips binary noise (`0.0425 → 0.04250000000000000305 → 0.0425`); rounding raw Double by scale could drop a step |
| Quantize | Tai's rounding: **minimal increment** via `roundedToBolusIncrement(increment: bolusIncrement)` (increment from `PumpIncrementResolver`), basal rates via `roundBasal` (nearest over `supportedBasalRates`, cap → `flooredToSupportedBasalRate`); WP4's `floorToSupported` floor is a Boost-side choice to reconcile with this | grid values are table entries |
| SMB low-temp route | `q(min(roundRate(r), B_s))` (`B:BoostV1Engine.swift:1584/:1620` 2-place value kept as oracle parity) | never carries a valid basal; `min` stops half-up rounding exceeding basal on tiny rates (0.0175, 29 min → 0.0169 → 0.02) |
| Recovery-TT rate / units | `q(·)` and **bolus-grid floor** for units | scale 1.0 returns `v` exactly |
| Primer | `primerRate = B_s + extraRate` in `Decimal`, then `q(·)`, then envelope | `B_s + k·step` is on grid |
| **Enactment** | `enactPumpRate = (u100Rate / c).precisionRounded()` (`T:APSManager.swift:463–475`), then pump `roundToSupportedBasalRate` (floor). Gate #2 re-derives `pumpRate × c` and requires **equality** with decision | `0.0425 / 0.1 = 0.425` is on the 0.025 grid; floor is identity |
| History / ledger | ledger stores pump rate, U100 rate **and c**; `TempBasalStored.rate = pumpRate × c` rounded to `bolusIncrement` | exact only in supported grid combos |

`BoostQuantizer` (WP4 §3) is the pure-function implementation of the above:
`roundRate`, `floorToSupported`, `quantizeEngineOutput`, `smbLowTempRate`, `primerRate`,
`recoveryTTRate`, `recoveryTTUnits`, `enactPumpRate`, `rederiveU100`. All `Decimal` in/out,
invalid grid ⇒ `nil` ⇒ fail-closed. No pump object, no settings, no clock.

### 3.2 Configuration gate — `BoostRuntimeMode` (WP4 §7, EV2)

Evaluated from raw `supportedBasalRates`, `supportedBolusVolumes` and `c` at runtime:

1. Raw grids validated **before scaling**: non-empty, finite, non-negative, strictly ascending
   bolus, no entry changed by 3-decimal rounding beyond double noise; `v₁ > 0`.
2. `S_U100 = raw.map { Decimal($0).rounded(scale: 3) * c }` — rounded(scale: 3) **only on the
   raw pump entry**, never re-rounded after × c.
3. Every normalized basal entry is an integer multiple of `v₁` (rules 1–4 in EV2).
4. If the check fails → **Active unavailable**: visible `.lockedShadow` with reason
   `gridUnsupported` ("pump grid unsupported at this concentration"); execution resolves only to
   shadow/off per the shadow flag; **no Boost command is issued**. At `c = 1` every kit passes
   the grid check; Dana/Tandem still fail exact identity.

### 3.3 Gate #2 — `BoostEnactGuard` (WP4 §8): re-read everything per pump call

Invoked by the enactor **immediately before each pump call and after every `await`**. Inputs are
live providers, never values carried forward from the cycle build:

- **Re-read list:** mode · profile id + revision · concentration · increments · algorithm ·
  unlock generation · closed-loop state · pump status (suspended, bolus in progress, running
  temp) · pump identity · decision age · ledger.
- **Fresh IOB** (`BoostReconciliationEvidence`) and envelope `Ex` recomputed at `clock.now` on
  every `evaluate`; before an SMB, the **confirmed** temp state from a fresh pump status read.
- **Final arguments only**: enactor derives one typed `PumpCommandArguments{rate,
  durationMinutes, bolusVolume}` using the same kit grid/rounding functions it will call, and
  passes **those** to the guard before `recordIntent` or any pump call.
- **Identity re-derivation after pump rounding:**
  - temp: `pumpRate = enactPumpRate(u100Rate, c)`, then pump floor; guard re-reads the pump's
    **reported** rate and requires `rederiveU100(reportedPumpRate, c) == decision.tempRate`;
  - SMB: `pumpVolume = (smbUnits / c)` floored to `bolusIncrement`, then pump
    `roundToSupportedBolusVolume`; re-derive and compare;
  - duration: exact positive integer accepted by the kit call; reject nil, fractional, zero,
    overflow, kit-normalized value differing from that integer.
- **Any mismatch → the zero-additional-insulin rule** (guard only ever **reduces** — never
  raises). A floor that changed the rate ⇒ zero additional insulin.
- Every `await` re-enters `evaluate` with fresh re-reads (mode, unlock generation, closed-loop,
  concentration, increments, pump identity, fresh IOB). After a `recordIntent` save/serializer
  wait and immediately before the pump invocation → evaluate again with newly derived
  arguments; a pre-call failure writes a durable `abortPreCall` proof and makes **no** pump
  call.
- Temp-only decision path: evaluate once (steps 1/3/4); no SMB re-check exists without an SMB
  step.

### 3.4 Concentration changes (Q6.3.2, Q4 G3, WP4 §13.6)

- Every decision record carries the concentration `c` at issue; gate #2 refuses when the
  record's `c` ≠ current `c`. `BoostEnactor` refuses the cycle on a concentration change.
- History across a concentration change: event-time provenance is computed per row — an SMB at
  23:58 with U10 set at 00:01 is **UNCERTAIN** (transition within δ = pump-clock tolerance,
  floor 10 min); an SMB at 23:30 with the same change is **MIS-STAMPED** (clean receipt under
  U10, event-time factor U100 proven over `[t − δ, t + δ]`). In both cases the day is excluded
  from auto-config and the live raise cap holds until event time + DIA.
- Grid-unsupported at the current `c` never silently falls back to nearest/rounded delivery.

### 3.5 What Boost must NOT rely on

- Do **not** rely on pump-side limit enforcement: Omnipod logs a temp-limit violation without
  refusing; Medtrum and MockKit check nothing. The app cap (`M`, `B` in U100; pump volume
  limit sent as `M / c`, `B / c`) is mandatory on every kit.
- Do **not** cap at `min(M, M·c)` (halves a diluted-insulin user's max dose) — fix the
  boundary conversion.
- Do **not** round the running temp or `B_s` with `rounded(toPlaces:)`.
- Do **not** apply flat three-decimal rounding to a concentration-scaled value.
- Do **not** reimplement rounding: use Tai's minimal-increment primitive
  (`roundedToBolusIncrement(increment: preferences.bolusIncrement)` / `roundedWithIncrement`),
  `roundBasal` with its `maxSafeBasal` cap, and the increments from `PumpIncrementResolver`.
- Do **not** use `roundBasal` (nearest) where a floor is required.
- Do **not** feed a pump-volume-typed number (e.g. Dana's returned limits) into a U100 cap.

---

## 4. Hotfix surface for Tai (minimal, non-Boost)

Ordered by impact for `c ≠ 1`:

1. **Single source for the effective caps (U100 domain).** Add one helper, e.g.:

   ```swift
   // U100-domain caps are the user's insulin units; convert ONLY at the pump edge.
   maxBolusU100 = M                  // user insulin-unit cap (unchanged)
   maxBasalU100 = B                  // oref: R <= min(B, maxSafeBasal)
   deliveryLimitBolusVolume = M / c  // what syncDeliveryLimits must receive (pump volume)
   deliveryLimitBasalVolume = B / c
   ```

   Use `M`/`B` (no `min` with `M·c`) wherever Tai caps a dose/rate today:
   - `roundBolus` / `Decimal+Extensions` `min(result, maxBolus)` (`T:APSManager.swift:708–716`,
     `Decimal+Extensions.swift:69–70`)
   - manual temp basal `min(rate, B)` before `÷ c` (`T:APSManager.swift:817–819`)
   - oref profile `profile.maxBasal` (`ProfileGenerator.swift:176`) — feeds the envelope bound
     `R ≤ min(B, maxSafeBasal)`; decide whether oref's own cap moves with it (X1 scope, D7 approved)
   - MDT buggy-TBR filter already works in pump volume — keep as is (`DeviceDataManager.swift:592–600`)

2. **`DeliveryLimits` at the pump boundary.** Today the raw `M`/`B` are handed to
   `syncDeliveryLimits` and the kit reads them as pump volume (`DeviceDataManager.swift:125–132`;
   `UnitsLimitsSettingsProvider.swift:35–41`; `PumpConfigProvider.swift:45`;
   `NightscoutConfigProvider.swift:37`). Fix the boundary:
   - send `M / c` and `B / c` (pump volume) so the pump enforces the same insulin-unit cap
     `U ≤ M` (at U50: 20 volume for a 10 U cap; at U200: 5 volume);
   - convert the read-back before storing `pumpSettings` (`× c` where the kit returns pump
     volume — Dana returns the pump's own numbers, `DanaKitPumpManager.swift:1284–1288`);
   - the attach path (`DeviceDataManager.swift:132–136`) deliberately discards the return value —
     revisit it.
   - Do **not** instead lower the app cap to `min(M, M·c)` / `min(B, B·c)` — at U50 that halves
     the user's max bolus and blocks doses that a properly configured pump delivers.

3. **Keep the rounding chain, but state it as Tai does it — minimal increment, not a scale**
   (corrected 2026-01-02): increments come from `PumpIncrementResolver` (`bolusIncrement` /
   `basalIncrement`, pump's smallest step × c); rounding uses
   `roundedToBolusIncrement(increment:)` / `roundedWithIncrement` (bolus `.down` +
   `min(result, maxBolus)`, pump→U100 `× c` then `.plain` with `bolusIncrement`); basal rates
   use `roundBasal` (nearest over `supportedBasalRates`, cap → `flooredToSupportedBasalRate`);
   `roundRate` (12 significant digits) is only the binary-noise strip; the enact edge is
   `adjustPumpedRateToConcentration` `÷ c` + `precisionRounded()` then the pump's
   `roundToSupportedBasalRate` floor.

4. **Guard concentration change between determination and enactment.** At minimum refuse
   enactment when `c` changed since the determination was produced (Boost does this via the
   decision record `c` + gate #2; for oref the same check belongs at the enact edge:
   `APSManager.adjustPumpedRateToConcentration` callers `:935–954`).

5. **Grid-support gate for concentrated insulin.** Until X2 exists, evaluate the EV2 grid rule
   (`supportedBasalRates`, `supportedBolusVolumes`, `c`) and treat unsupported combos as not
   eligible for pre-scaled rates (visible state, no silent nearest-rounding). X2 (D8, approved)
   later snapshots `c` on `PumpEventStored` and rounds imported rates to the basal grid.

6. **Tests / invariants to prove the hotfix** (from Q6.3.2 and WP0):
   - `0.0425` U/h at U10 on the 0.025 pump grid reaches the pump as `0.425` and re-derives to
     `0.0425` bit-for-bit (`==` on `Decimal`); `0.0125` at U50 → `0.025` → `0.0125`.
   - Caps: `M = 10, c = 0.5` ⇒ U100 cap `10` U, DeliveryLimits sent `20` pump volume (pump
     allows `20 × 0.5 = 10` U — the intended dose is NOT capped to 5); `M = 10, c = 2` ⇒ cap
     `10` U, sent `5` volume. Same for `B`.
   - Unsupported rows (Minimed ≤ x22, Dana, Tandem, MockKit custom) are rejected at the gate,
     not rounded.
   - Concentration change mid-cycle: enactment refused (record `c` ≠ current `c`).

---

## 5. Related decisions (already answered by Robert)

| | Decision | Effect |
|---|---|---|
| D7 | Yes, **X1** — general SMB max-bolus clamp for all algorithms | Separate card; changes oref on purpose |
| D8 | Yes, **X2** — concentration snapshot on `PumpEventStored` + basal-grid rounding of imported rates | Separate card; relaxes grid/evidence restrictions only once verified |
| D1–D6, D9 | See `BOOST-ARCHITECTURE.md` decision table (t_2ba52bc8) | unchanged |

X1 and X2 are separate cards; this hotfix document is the extraction, not a Boost WP.
