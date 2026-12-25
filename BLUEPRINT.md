# SpelKracht — Architecture & Pedagogy Blueprint

## 1. Pedagogical Design (4e Middelbaar Vlaanderen + Invisible Remediation)

### Three Hidden Mastery Tiers
To avoid embarrassing a 15–16-year-old with "primary school" labels, rules are grouped by **topic**, while internally tagged with a tier (`1 = Basis`, `2 = 1ste graad`, `3 = 2de graad`):

| Category | Rules Covered | Tier |
|---|---|---|
| **Klanken & Woordbeeld** | `g/ch` (*toch/tog, nog/noch, ligt/licht*), `ei/ij`, `au/ou`, verlengingsregel `d/t` (*hard/hart*), open/gesloten lettergrepen (*onmiddellijk, verrassing*) | 1 |
| **Werkwoorden — Basis** | Tegenwoordige tijd `d/t` + inversie (*vind jij / vindt hij*), gebiedende wijs, verleden tijd & voltooid deelwoord (*'t kofschip-x*, `dd/tt` zoals *antwoordde*) | 2 |
| **Werkwoorden — Gevorderd** | Bijvoeglijk gebruikt voltooid deelwoord (*verbrande taart* vs *verbrandde*), Engelse leenwerkwoorden (*geüpdatet, gedownload, geliket, gecrasht, gesmst*) | 3 |
| **Samenstellingen** | Aaneenschrijven vs. los (*langetermijnplanning, teveel/te veel, tenminste/ten minste*), tussen-n (*pannenkoek* vs *zonneschijn, beregoed*), tussen-s (*stationschef*) | 3 |
| **Tekens in Woorden** | Koppelteken (*auto-ongeluk, tv-programma, ex-vriend*), trema (*zeeën, reëel, geïnteresseerd*), apostrof (*auto's, Lars', oma'tje* vs *bureaus, cafés*) | 3 |
| **Leenwoorden & Hoofdletters** | Frequente Franse/Griekse/Latijnse leenwoorden (*enthousiast, financieel, psychologie, parallel*), hoofdletters (*Nederlands, Belgisch* vs *de middeleeuwen, het zuiden*) | 2–3 |

### Daily & Weekly Loop
1. **Onboarding Diagnostic (~20 items, 5 min):** Samples 1–2 items per rule across all 3 tiers. Sets initial `RuleMastery` scores (`0.0–1.0`) so weak foundations (like `g/ch`) surface immediately.
2. **Daily Drill (~12 items, 5–7 min):**
   - **55%** Current weakest/focus rules (plus any active Parent *Stealth Boost* or personal Mistake Bank items)
   - **30%** Spaced repetition due reviews (`nextReviewDate <= today`)
   - **15%** Mixed curveballs from already-mastered rules (interleaving)
   - Mixes all 4 modes: **Invuloefening** (typed), **Snelle Reflex** (choice), **Mini-dictee** (`nl-BE` audio), and 1 **Foutenjacht** paragraph per session.
3. **Mandatory Revenge Round (*Herkansing*):**
   - Any item missed during the drill shows a crisp 1-line Dutch rule card (*Waarom?*) and enters the end-of-session Revenge Round.
   - The session only completes once all missed items are typed correctly.
4. **Weekly Test (*Weektoets*, unlocked Fri–Sun or every 7 days):**
   - 20 mixed items, no hints, no instant rule cards until the end.
   - Scores ≥ 80% unlock a weekend bonus (**+20 min YouTube**) and a **Streak Freeze**.

---

## 2. YouTube Screen Time Reward Architecture (0 min Base)

### Core Principle
Apple does not allow apps to modify built-in Screen Time App Limits. Therefore, **SpelKracht owns the YouTube quota**:

```mermaid
flowchart LR
    Midnight["00:00 Daily Reset"] --> ShieldOn["YouTube App + youtube.com SHIELDED (0 min budget)"]
    ShieldOn --> Drill["Son completes Daily Drill + Revenge Round"]
    Drill -->|"Finished (<85%)"| Tier1["Budget = 5 min"]
    Drill -->|"Finished (>=85%)"| Tier2["Budget = 10 min"]
    Drill -->|"Weektoets >=80%"| Tier3["Bonus +20 min"]
    Tier1 & Tier2 & Tier3 --> Unshield["Remove Shield + Start DeviceActivityEvent(threshold: budget)"]
    Unshield --> Watch["Son watches YouTube"]
    Watch --> Threshold["DeviceActivityMonitor.eventDidReachThreshold()"]
    Threshold --> ReShield["Re-apply ManagedSettingsStore Shield"]
```

### Teen-Proofing Checklist
- **Both App + Web:** `FamilyActivitySelection` stores both `applicationTokens` (YouTube app) and `webDomainTokens` (`youtube.com`, `m.youtube.com`, `youtu.be`). Both are shielded simultaneously.
- **Zero-trust persistence:** Shared state (`earnedMinutesToday`, `usedBudgetDate`, `selection`) lives in an **App Group** (`UserDefaults(suiteName:)`), readable by both the main app and the `DeviceActivityMonitorExtension` + `ShieldConfigurationExtension`.
- **Midnight reset:** A `DeviceActivitySchedule` running `00:00 → 23:59` daily calls `intervalDidStart` in the monitor extension at midnight, automatically re-applying the shield for the new day even if the main app was never opened!
- **Exact cumulative budgeting:** If he earns 5 min first, watches 5 min (gets shielded), and later does a *Weektoets* for +20 min, we increment `earnedMinutesToday` from 5 → 25 and re-register the daily `DeviceActivityEvent` threshold at `DateComponents(minute: 25)`, then lift the shield.

---

## 3. Hybrid YouTube RSS + Gemini Sentence Pipeline

### Why Hybrid?
LLMs occasionally make Dutch spelling errors if left unguided. Our pipeline separates **orthographic truth** from **creative context**:

1. **Fetch Topics (Free, No Key):** Poll public RSS XML feeds for his favorite YouTube channels:
   `https://www.youtube.com/feeds/videos.xml?channel_id=UCX6OQ3DkcsbYNE6H8uQQuVA` (MrBeast), plus any channels added in Parent View.
2. **Pick Verified Targets:** Select 15–20 verified target words from `seed_exercises.json` / `spelling_rules.json` (weighted toward his weak rules + Stealth Boosts).
3. **Generate via Gemini REST (`gemini-2.5-flash`):** Structured JSON output (`responseMimeType: "application/json"`) instructing Gemini to write natural **Belgian Dutch (`nl-BE`)** fill-in-the-blank sentences referencing the recent video titles, using the **exact** supplied target word and blank placeholder `___`.
4. **Deterministic Validator (On-Device Swift):**
   - Verifies sentence contains exactly one `___`.
   - Verifies `expectedAnswer` matches our verified dictionary entry verbatim (case-insensitive check where appropriate, case-sensitive for capitalization rules).
   - Verifies the sentence does not accidentally leak the answer right next to the blank.
   - Rejects any malformed item silently and falls back to the offline verified seed bank.
5. **Weekly Background Batch:** Refreshes up to 30 fresh themed sentences once per week (or on manual tap in Parent View). Costs pennies/month and guarantees drills work 100% offline.

---

## 4. Universal App + CloudKit Parent/Child Sync

Because Dad and Son have **two separate Apple IDs** (in Apple Family Sharing), standard SwiftData private-only sync will NOT sync between their phones. Instead:

- **One App Binary, Two Modes:**
  - **Leerlingmodus (Default on Son's iPhone):** Dashboard, Drills, Skill Map, Mistake Bank, plus a **PIN-locked Parent button** (useful for initial Screen Time setup directly on his device).
  - **Oudermodus (On Dad's iPhone):** Accepts a `CKShare` invitation from the child's device. Shows:
    1. **Weekly Digest:** Days practiced, Weektoets scores, YouTube minutes earned, top 3 weak rules.
    2. **Stealth Boost:** Quietly pin 1–3 rules (e.g., `g/ch`) or add specific target words (e.g., `toch` with hint/distractor `tog`) to his queue.
    3. **Reward Settings:** Adjust base budget (`0`), tier-1 bonus (`5`), tier-2 bonus (`10`), accuracy threshold (`85%`), and YouTube channel IDs.
- **CloudKit Topology:**
  - Child's device creates a custom zone `SpelKrachtFamilyZone` in its Private DB and shares it via `CKShare` (Read/Write) with the Parent's Apple ID.
  - Lightweight records synced: `DailySummary`, `RuleMasterySnapshot`, `StealthBoostItem`, `ParentConfig`.
  - All high-frequency drill state stays fast & local in `SwiftData`.

---

## 5. UX & Anti-Cheat Guardrails

- **Keyboard Hygiene:** Every text input uses `.autocorrectionDisabled(true)`, `.textInputAutocapitalization(.never)` (except capitalization rules where shift is allowed), and a custom `UITextField` wrapper (`NoCheatTextField`) setting `spellCheckingType = .no`, `smartQuotesType = .no`, and `inlinePredictionType = .no`.
- **Minimum Read Time:** Submit button ignores accidental double-taps within 400ms.
- **Dark-first Teen Aesthetic:** High-contrast slate/indigo UI with subtle haptic feedback (`UIImpactFeedbackGenerator`), clean typography, and zero patronizing mascots.
