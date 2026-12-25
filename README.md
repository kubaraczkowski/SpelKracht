# SpelKracht — Dutch Spelling Trainer + YouTube Time Unlock (iOS)

A teen-friendly iOS spelling trainer tailored for **4th year secondary in Flanders (*4e middelbaar / 2de graad*)** with invisible remediation of foundational rules (like `g/ch`, `ei/ij`, `dt`), YouTube-themed sentence generation (MrBeast, gaming, F1, etc. via YouTube RSS + Gemini), a Parent companion mode via CloudKit, and automated iOS Screen Time rewards (**0 min base YouTube → unlock +5m / +10m daily via drills, +20m via *Weektoets***).

> **Note:** This folder is a clean, Mac-ready Xcode starter package generated on Linux. Follow the setup checklist below on your Mac to compile and install directly onto your son's and your own iPhone.

---

## Folder Structure

```text
SpelKracht/
├── README.md                              # This file — Mac & Xcode setup checklist
├── BLUEPRINT.md                           # Full pedagogy, Screen Time, CloudKit & LLM design
├── Data/
│   ├── spelling_rules.json                # 18 rules across Basis, 1ste graad & 2de graad
│   └── seed_exercises.json                # 65+ verified exercises across all 4 drill modes
└── Sources/
    ├── App/
    │   ├── SpelKrachtApp.swift            # App entry point, SwiftData container & root tabs
    │   └── AppConfig.swift                # Shared App Group IDs, CloudKit & reward defaults
    ├── Models/
    │   ├── SpellingModels.swift           # Rules, Exercises, Attempts, RuleMastery, RewardLedger
    │   └── SpacedRepetitionEngine.swift   # Diagnostic, daily mix, SM-2-lite SRS & Revenge Round
    ├── Views/
    │   ├── HomeDashboardView.swift        # Teen dashboard + YouTube reward gauge
    │   ├── DrillSessionView.swift         # Session runner, Revenge Round & score summary
    │   ├── DrillComponents/
    │   │   ├── TypingDrillView.swift      # Fill-in-the-blank (autocorrect & spellcheck OFF!)
    │   │   ├── FoutenjachtView.swift      # Tap-and-fix 2–3 hidden typos in a paragraph
    │   │   ├── QuickReflexView.swift      # Rapid rule-choice drill (g/ch, d/t/dt, trema...)
    │   │   └── MiniDicteeView.swift       # Flemish nl-BE AVSpeechSynthesizer audio dictation
    │   ├── SkillMapView.swift             # Mastery bars + "Voeg eigen fout toe" mistake bank
    │   └── ParentPortalView.swift         # PIN-locked parent controls, Stealth Boost & digest
    ├── Services/
    │   ├── ScreenTimeManager.swift        # FamilyControls + ManagedSettings + DeviceActivity
    │   ├── YouTubeSentenceService.swift   # Free YouTube RSS fetcher + Gemini REST generator
    │   └── CloudKitSyncService.swift      # CKShare parent↔child sync for progress & Stealth Boost
    └── Extensions/
        ├── DeviceActivityMonitorExtension.swift  # Re-shields YouTube when earned budget expires
        └── ShieldConfigurationExtension.swift    # Custom YouTube lock screen ("Verdien tijd!")
```

---

## Mac & Xcode Setup Checklist

### 1. Prerequisites on Mac
- **macOS + Xcode 16+** (iOS 17.0+ deployment target; iOS 18+ recommended).
- **Paid Apple Developer Program membership (\$99/year)** — required for `Family Controls (Development)` and `CloudKit`.
- **Apple Family Sharing** enabled with your son's Apple ID configured as a **Child** account (lets `AuthorizationCenter` lock YouTube with parent approval so he can't disable it).
- **Gemini API key** (from Google AI Studio) stored in the PIN-locked Parent view (stored in Keychain / local settings, never hardcoded in git).

### 2. Create the Xcode Project & Targets
1. Open Xcode → **File → New → Project → iOS App**
   - Product Name: `SpelKracht`
   - Interface: `SwiftUI`, Storage: `SwiftData`, Language: `Swift`
   - Organization Identifier: e.g. `be.jouwnaam` → Bundle ID: `be.jouwnaam.SpelKracht`
2. Add **2 App Extension targets** (**File → New → Target**):
   - **Device Activity Monitor Extension** → name `SpelKrachtMonitor` (`be.jouwnaam.SpelKracht.Monitor`)
   - **Shield Configuration Extension** → name `SpelKrachtShield` (`be.jouwnaam.SpelKracht.Shield`)
3. Add the files from `Sources/` and `Data/` into the corresponding Xcode targets:
   - `Sources/App`, `Sources/Models`, `Sources/Views`, `Sources/Services`, and `Data/*.json` → **SpelKracht** target (ensure `Data/*.json` is in *Copy Bundle Resources*).
   - `Sources/App/AppConfig.swift` → checked for **all 3 targets** (main app + both extensions).
   - `Sources/Extensions/DeviceActivityMonitorExtension.swift` → **SpelKrachtMonitor** target only.
   - `Sources/Extensions/ShieldConfigurationExtension.swift` → **SpelKrachtShield** target only.

### 3. Capabilities & Entitlements (All 3 Targets!)
In **Signing & Capabilities** (select your paid Developer Team):
- **SpelKracht (Main App):**
  - `App Groups` → add `group.be.jouwnaam.SpelKracht` (update `AppConfig.appGroupID` to match!)
  - `Family Controls` (Development)
  - `iCloud` → check **CloudKit** → create container `iCloud.be.jouwnaam.SpelKracht`
  - `Background Modes` → check **Remote notifications** (for CloudKit sync)
- **SpelKrachtMonitor (Extension):**
  - `App Groups` → same `group.be.jouwnaam.SpelKracht`
  - `Family Controls` (Development)
- **SpelKrachtShield (Extension):**
  - `App Groups` → same `group.be.jouwnaam.SpelKracht`
  - `Family Controls` (Development)

### 4. First-Run Setup on Both iPhones
1. Connect your **son's iPhone** via USB (or wireless debugging), build & run `SpelKracht`. Direct Xcode Development builds on a paid account stay valid for **1 year** (no App Store review needed!).
2. Open **Parent View** (default PIN `1234`, change immediately):
   - Tap **Authoriseer Schermtijd (Kind)** → approve with your Parent Apple ID.
   - Tap **Kies YouTube App & Domeinen** → select **YouTube** app AND **youtube.com** web domain (blocks the Safari loophole!).
   - In iOS **Settings → Screen Time → Content & Privacy Restrictions → iTunes & App Store Purchases**, set **Deleting Apps = Don't Allow** so the app cannot be uninstalled.
   - Remove any conflicting Apple built-in App Limit on YouTube (SpelKracht now owns the YouTube quota!).
   - Paste your Gemini API key and customize his favorite YouTube Channel IDs.
   - Tap **Deel met Ouder-iPhone** to generate the CloudKit share link.
3. Install `SpelKracht` on **your own iPhone**, accept the CloudKit share link, and switch to **Oudermodus** to view weekly digests and send Stealth Boosts.
