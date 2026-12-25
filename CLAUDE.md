# DONNA — Project Memory for Claude Code

## Automated Progress Log
<!-- auto-status: awaiting-review -->
<!-- sessions-since-review: 0 -->
<!-- review-threshold: 3 -->
- 2026-07-08 14:29–14:33 — Session #1 — bug fix: routed ProactiveMonitor.createProposalIfNew through CommandHandler instead of writing ChatMessage directly to modelContext; also gate dedup-key storage on successful persistence so a failed proposal insert can retry. Build: verified. Next: continue V2-S1 cleanup — audit ChatView.handleSend + persistAssistantResponse + markAllAssistantMessagesRead, which still bypass CommandHandler.
- 2026-07-08 14:36–14:41 — Session #2 — bug fix: added .postUserMessage / .markAssistantMessagesRead commands and routed ChatView.handleSend, persistAssistantResponse, markAllAssistantMessagesRead through CommandHandler so no chat mutation writes to modelContext directly anymore. Build: verified. Next: SettingsView.clearChatHistory and DONNAApp.deleteTestMessagesOnce still bypass CommandHandler — route them through a new .clearChatHistory command.
- 2026-07-08 14:44–14:48 — Session #3 — bug fix: added .clearChatHistory command and routed SettingsView.clearChatHistory + DONNAApp.deleteTestMessagesOnce through CommandHandler. With this, every ChatMessage mutation in the codebase now flows through CommandHandler. Build: verified. Next: V2-S2 weekly summary (Wochenzusammenfassung) — a ProactiveMonitor.generateWeeklySummaryIfDue that fires Sunday evening and posts a briefing-style ChatMessage.
- 2026-11-25 — Session (Claude, direct on Mac) — V2-S1 finished (persist(), last bypasses, expiring seenKeys), shared undo stack, DayView overlap lanes + all-day banner. Build: verified (xcodebuild, fresh DerivedData). Later the same day: weekly summary, orphan purge, full undo system + toast + ⇧⌘Z menu, onboarding colour fix, inline proposal editing, recurring events, unread-badge fix — each build-verified and tested live in the running app (computer use). Then: recovery day, Someday stack, empty states, themes + design pass, Stopp button, series hint, night note, on-device week overview.
⏸ Automation paused — please visually test in Xcode before continuing.

## What is DONNA
Personal AI secretary app for iOS and macOS. Combines calendar, tasks, routines, and an AI chat interface. Core philosophy: **consent-first** — the AI suggests, the user confirms. No action without explicit approval. Designed especially for people who struggle with self-organisation.

Project path: `~/Developer/DONNAv1/`
Xcode scheme: `DONNA` (not DONNAv1)
Language: SwiftUI + SwiftData
AI backend: Google Gemini API (`gemini-3.6-flash`, fallback `gemini-3.5-flash-lite`)
Sync: iCloud/CloudKit (temporarily disabled — no paid Apple Developer account yet)
GitHub: https://github.com/thiiess/DONNAv1 (public — never commit secrets)

---

## Architecture — Read This First

### Data flow
All state changes flow through `CommandHandler`. This is intentional and must not be bypassed. No view may write to SwiftData directly.

```
User input → InteractionOrchestrator → CommandHandler → SwiftData models
                      ↕
             InternalAssistantClient (Gemini — DONNA chat)
             ExternalResearchClient  (Gemini — web research, isolated)
```

### Data lifecycle (HOT / WARM / COLD)
- **HOT**: active day's events and tasks — always in memory
- **WARM**: last 30 days — loaded on demand
- **COLD**: archived — queried only on explicit search

### Two Gemini clients — never merge them
- `InternalAssistantClient` — powers the DONNA chat interface
- `ExternalResearchClient` — isolated external research, completely separate context

### Gemini multi-turn — how it works
- `tagPrefix(for:)` reconstructs type tags in conversation history before sending to Gemini
- When answering a clarification, the message is dynamically restructured as explicit question+answer pair
- Replies are structured JSON (`responseJsonSchema`), mapped back to the tag format for `ResponseParser`. All proposal fields are required-but-nullable, otherwise Gemini drops them
- **Never** append a trailing model turn (prefill): Gemini rejects it with error 400

---

## V1 Bug Status

### ✅ All V1 bugs fixed (June 2026)
1. **Proposal confirmation not executing** — FIXED. `confirm()` guards on `pendingProposalJSON`, persists "Erledigt." on success, input blocked during `awaitingConsent` phase.
2. **Task swipe-to-complete unreliable** — FIXED. Replaced with `.contextMenu` on macOS (right-click), swipe actions kept on iOS via `#if os(iOS)` guard.
3. **DONNA requires multiple prompts / loses context** — FIXED. Tag prefixes reconstructed in history. Dynamic message restructuring + `[PROPOSAL]` prefill for clarification turns.
4. **No edit/delete UI for calendar events and tasks** — FIXED. `EventDetailView` and `TaskDetailView` fully rewritten as sheets with edit/save/delete. Week view tap → EventDetailView.
5. **Raw API errors shown to user** — FIXED. 503/429/401 mapped to German strings. Retry logic (3 attempts, 2s delay). Debug labels in DEBUG builds only: `[Debug: 503 Gemini]`, `[Debug: parse error — missingTypeTag]`.

### ⚠️ Known remaining issues
- **No sync** between Mac and iPhone (needs the paid developer account). Export/import in the settings is the manual way.

---

## V2 Status
Source of truth for open bugs: `DONNA_SPEC_V2.md` → „Bekannter Stand". Short version (25.11.):
- **V2-S1 Code-Cleanup**: ✅ DONE — no ChatMessage/SwiftData write bypasses CommandHandler anymore; every handler saves via `persist()`
- **V2-S2**: ✅ Morgenbriefing + Wochenrückblick (Sunday, Settings toggle, DEBUG button)
- **V2-S3**: ✅ Undo (one level, every data command, toast + Bearbeiten → „Rückgängig: …" ⇧⌘Z). ✅ Erschöpfungs-Modus (recovery day via chat, `exhaustion_day_<date>` preference — not a ContextMode). ✅ Kontext-Gedächtnis: an unanswered DONNA question is re-asked once after 24h („Kurz nachgefragt: …"). Time-bound contexts („Prüfung am 15. Mai" → reminder) open
- **V2-S4**: ✅ clarification flow + inline „Ändern" on proposals + Stopp button (Esc). Edit last message / regenerate / dictation open
- **V2-S5**: repeated one-off event (3 distinct weeks, same weekday+hour) → one-time series hint. Energy profile / sport intelligence open
- **V2-S6**: ✅ conflict detection, overlap lanes, recurring events (weekly/biweekly), Someday stack, preparation time (`prepTimeMinutes`). Task dependencies open
- **V2-S7**: ✅ themes + own visual identity, inviting empty states, night note. Micro-interactions open
- **V2-S12 CloudKit**: not started (needs the paid account)
- **16.12.2026**: the open points above that need no paid account are done: edit/regenerate/dictation (S4), focus time and sport/learning rules (S5), other calendars read-only (S6b), task dependencies and yearly visits (S6), night colours and haptics (S7), rejection tracking, full evenings and tone by time of day (S8), Siri shortcuts (S9). Later that night also: written answers to proposals, looking ahead to exams, day widget, Live Activities, uncertain readings. Left: Apple Health (S10) and CloudKit (S12).

---

## Critical Rules — Never Break These

### SwiftData naming
`Task` conflicts with `Swift.Task`. Always use explicit namespace:
- Model class: `DONNATask` (not `Task`) — file is `Task.swift` but class is `DONNATask`
- When calling Swift concurrency: `Swift.Task { ... }`

### Platform guards
macOS and iOS have different APIs. Every UIKit-only feature needs a guard:
```swift
#if os(iOS)
// iOS-only code here
#endif
```
Check every file you touch — missing guards cause build failures on macOS.

### Threading
- All SwiftUI views and `@Observable` classes must run on `@MainActor`
- Network calls (Gemini API) must run off the main thread — use `async/await` in a `Task { }`
- Never do SwiftData queries in `init()` — defer until the view is in the hierarchy
- Do NOT add `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` to project.pbxproj — removed intentionally (pinned URLSession to main thread causing 120s freezes)

### Gemini API
- Model strings: `gemini-3.6-flash`, fallback `gemini-3.5-flash-lite` on overload/timeout (since 12.12.2026). The API key goes in the header, never in the URL
- API key lives in Keychain via `KeychainHelper` — never hardcode, never print
- Free tier: 503 errors are common under load — retry logic already handles this

### Models (B1)
- Every Gemini call of the chat goes through `AssistantModel` (`AI/AssistantModel.swift`): one `ModelRequest` = instructions + turns + JSON schema. `ModelChoice` decides which model does which job. Overload/timeout: next model, then one more try after 2 s.
- Before switching a model, run `ModelEvalTests` (real network, skipped by default, see TESTING.md). 15.12.2026: every answer that arrived was right (8/8 entry changes, 8/8 chat, two 503s).
- `ExternalResearchClient` stays separate and does not use `ModelChoice`.

### Changing entries by talking (EntryTalk)
- „Verschieb den Zahnarzt auf Freitag" or „DONNA fragen" in an editor. `EntryTalk` finds the entry on the device, `EntryChange.parse` reads the sentence by rules, and only if that fails a model is asked. The model gets kind, time and the sentence **without the title**.
- The result is always a normal proposal card. Ids in `updateEvent`, `deleteTask` etc. come from the device, never from Gemini — do not add these types to the Gemini prompt or schema.
- „nicht löschen" / „noch nicht erledigt" must never match (tested).

### Daily use
- Tasks: `dueTimeIncluded` says whether the due date has a time; without one it is stored as midnight. Reminder 30 min before, or 9:00 if there is no time and no morning briefing.
- Annual events are stored once: ask `event.occurs(on:)`, never compare `startTime` with a day.
- Weekdays of a routine: `weekdayMask`, values as in `Calendar` (1 = Sunday). Gemini counts 1 = Monday; `buildCommand` converts.
- Navigation goes through `AppRouter.shared` (tab, chat subject, tapped notification).
- `BackupStore` writes one backup per day (14 kept). A new model field must also go into the snapshot structs in `UndoManager.swift` as an optional, otherwise it gets lost on undo **and** import.
- Looking at the app without touching real data: `-donna_demo YES` (in-memory example data), plus `-donna_tab tasks`, `-donna_sheet event`, `-donna_say "…"`.

### Series and several days
- `updateEventSeries(from:changes:)` changes an instance and all later ones; a new day moves every instance by the same number of days. All or nothing: one instance in the sleep window blocks the change.
- Holidays etc. are whole-day events whose `endTime` is 23:59 of the last day (`isMultiDay`). No extra field. They never conflict with timed events. In proposals the last day is `endDate`.
- Timed events may end the next day (end before start = +1 day, in the editor, `buildCommand`, `ProposalDraft`). They belong to their first day; only `DayView` also draws the rest via `carriesOver(into:)`.
- Sleep hours: DONNA never plans into them on her own (`.blocked`), but the user may: the editor asks once for a new time, the chat turns the block into „Trotzdem eintragen?" (`allowSleepHours`). Never refuse the user's own party.
- `repeatEvent` turns a single event into a series; its undo restores the original first, then deletes the rest.
- A proposal without data is asked for once more in `InternalAssistantClient.send`, then turned into a question. Never show a card that cannot be confirmed.

### Answering a proposal in writing
- While a proposal is open, every message goes to `answerProposal`, never to the normal chat. `ProposalTalk` reads it by rules; unknown capitalised words mean „something else" and must not move the open proposal. The result only changes the card, „ja" confirms.
- Overlaps are named on the card (`proposalWarning`) with the next free time, so `confirm()` does not ask about them again. Messages about existing entries (JSON with an `…ID`) are `isLocalOnly`.
- Gemini's `unsure` flag turns the card text into a question.

### Thies' iPhone
- Only for installing DONNA when he asks (`devicectl device install app`). Never launch, test, read logs, processes, files or the screen there (his rule, 16.12.2026). Testing happens on the Mac and in the simulator.

### Notifications
- `UNUserNotificationCenterDelegate` stays with completion handlers, called on the main thread. The async variants crash iOS the moment a notification is tapped (reproduced 16.12.2026).

### Routines set up by talking, and times that change
- Onboarding only asks which areas; `RoutineSetup` settles how often, when and how long in the chat (rules first, the model only for sentences they cannot read). Never create a routine with a time nobody chose.
- `Routine.isFlexible`: no fixed time. `FlexibleTime` offers times; the question is `OpenQuestionCard` (top of chat and „Routinen", until answered) plus the notification `flexask_…` with its own buttons. It offers free times between that day's entries. Until then the occurrence sits at midnight (`hasTime` = false).
- `Routine.intervalDays` (with `.custom`): every n-th day from `intervalStart`. A rhythm the model invents („biweekly") must never fall back to daily: `RoutineSetup` asks.
- Naming an existing routine with a rhythm or „variabel" changes it (`RoutineTalk`), never a second one. A model's `createRoutine` with an existing title becomes a change too; „Lieber zusätzlich" on the card keeps the other way open.
- `Activities`: an appointment of the same kind as a general routine („Gym", „Sport") can count as today's entry (`countAsRoutine`, sets `titleOverride`/`minutesOverride`). Read `occurrence.title` and `.minutes`, not `routine.title`, wherever one day is shown.
- `Ambiguity`: „morgen Uni" is asked about when a learning routine exists; an appointment time nobody said is asked for, not taken from the model.
- Dates: the device decides (`DayWords`), not the model. It gets a table of the next 14 days, `withRightDay` corrects its answer, and the card's text always comes from the proposal data (`ProposalDraft.summary`), never from the model's prose.
- Right after something was entered, „Freitag ist der 18.12." or „nein, erst um 11" changes that entry (`Correction`, `correction(of:for:)`), and only what the sentence says.
- A sentence about one day („morgen Sport 17-19 Uhr, Fußball") is `planRoutineOnce`; it must never change the routine. „ab Donnerstag" is `intervalStart`, for every rhythm.
- Turning a proposal down is answered in the chat, otherwise it looks accepted.
- `CalendarEvent.location` and `RoutineOccurrence.place`: stored addresses never go to Gemini (`ContextBuilder`, history, „Angepasst" messages with a place are local). Adding one by chat is read on the device (`PlaceTalk`). Map apps are opened by universal links (`MapLink`), suggestions come from `MKLocalSearchCompleter`.
- Settling a routine: `OpenQuestionCard` asks from the real end until the end of the next day, the follow-up notification 10 minutes after the end of every routine with a time (on by default); only older ones become a chat hint.
- `EveningRecap` (from the evening time, default 20:30, on by default): one star per completed routine, open ones one after another, optional `SkipReason`. Missed ones are never counted or rated there. The reasons feed the Sunday summary and `WeeklyCheckIn`, where adjustments are suggested. `-donna_recap YES` shows it in demo mode.
- `LearnSession` (Shared, pure): a learning block and its breaks; the 90 minutes count from the end of the last break. `LearnBoard.sync` takes the blocks from the plan on every `WidgetBridge.refresh`, breaks stay in the app group (`learn.json`). Every button (app, notification, `LearnPauseIntent` on the lock screen) goes through `LearnControl.apply`, which also re-plans the `learn_` notifications and the Live Activity. Learning blocks get no countdown activity.
- Hints have a place: `Hint.tab` decides between calendar, tasks, routines (`HintCard`, `ChatMessage.tabRaw`, badge on the tab) and the chat (nil, only for conversations). Tab hints are read, local, and never answered in the chat.
- `WeekGoal`: the goal of a week is the own plan minus a reserve, every routine counts the same, recovery days ask for nothing. `SkyReward.state` adds up finished weeks (`skylight_<week>`, written by `settle`, never lowered) minus what finds cost; a full light is a find (`skyfind_<week>`, saved before the animation). Nothing is lost, expires or is set against the plan in words: never write „x von y" about routines.
- `RoutineKind` (`Routine.kindRaw`, nil = build). must: `NotificationPlanner.mustReminders` groups by time (`must_<time>_<0…2>`), `MustCard` instead of „Wie lief es?", yesterday's open ones are skipped in `extendRoutineOccurrences`. due: exactly one open occurrence, kept by `CommandHandler.settleDue` (also after undo), never generated by `RoutineScheduler`. Check-in, `PlanFit`, follow-ups and recovery days only concern build. Never give dosage advice or say what to do about a missed medicine.
- `DayOverview` is the one sentence about a day (evening, morning, „Was steht heute an?“): events plus sport, learning and own routines from 30 minutes; „Muss sein“ only in the morning; care, food and sleep never. No setting for it.
- Calendar day: only what has no time stands above the grid. „Muss sein“ and tasks with a time are `DayView.Check`, one line at their time.
- Several times a day: `Routine.extraTimes`; a change of kind or times goes through `rebuildOccurrences`.
- Started counts: `completeOccurrence(id:minutes:)` with `actualMinutes`; „Fertig für heute" goes through `LearnControl.onFinish`. `PlanFit` turns real times and weeks into one question on the routines tab, at most every four weeks per routine.
- `SkyLayout` (preference `skylayout`): which finds stand in the sky of the week, chosen in `SkyPlaceView`. A new find goes nowhere by itself. `SkySnapshot.finds` holds only those, with their `place`; places stay above `Sky.weekTop` so the week's stars are never covered. Everything else is in `SkyCollection`, by `Kind.theme`; what is missing is a blurred silhouette and is never named.
- All drawing is in `SkyArt` and `SkyShapes`; `time: 0` is the still picture for widgets. New kind: add it to `SkyFind.Kind` (rarity, title, fact, `ground` if it stands on the hills) and draw it. Nothing comes twice while something is missing.
- `Text(date, format:)` takes the language of its surroundings („Wed" in the widget). In widgets use `date.formatted(style with de_DE)`.
- The briefing time follows the waking time (`BriefingTime`) until the user picks another one.
- Colours come from the observed `ThemeStore`. Do not rebuild the view tree on a theme change (`.id(theme)`): it throws the user back to the top.

### Looking ahead and remembering
- `Preparation`: free learning slots before an exam (`createEvents`, undone together), a task before other occasions, a routine from repeated learning, „auf morgen legen" after a recovery day. Titles are matched by word endings so „Klausurvorbereitung" is not an exam.
- Clocks: `ProactiveMonitor(now:defaults:)`, `InteractionOrchestrator(now:)`, `CommandHandler(now:)` and the planners' `now:` default to the real clock; simulated weeks pass their own clock and one `UserDefaults` suite per person. Chat messages are stamped with the handler's clock.
- `MemoryNote.fact`: only on an explicit „Merk dir, dass …". No automatic summaries of conversations: that would need a Gemini request each time and the user's yes. Decided 16.12.2026.
- Notification texts stay hand-written and rotating: the on-device model repeated itself, and Gemini would see titles and use up the 20 daily requests. For the same reason the big chat prompt is not split into several calls.

### DONNA's own hints
- `Hint` = key, kind, text, buttons (`HintAction`, stored as `ChatMessage.actionsJSON`). Only `ProactiveMonitor.post(_:)` creates them: one per run, none while another waits, each key once a week, always `isLocalOnly`. The button label must say exactly what happens, because tapping it is the consent.
- `DayAdvisor` turns `ScienceEngine` rules into hints. Judge the plan, never what was not done. Sleep is only ever „eingetragen", DONNA does not measure it.
- Three rejections of one `HintKind` → question whether to stop → preference `muted_hint_<kind>`, deletable in „Was DONNA weiß".

### Other calendars (EventKit)
- `ExternalCalendars.shared.events` are `CalendarEvent` values **outside** the database: read by views, conflict checks, briefing, overviews and hints. Never insert them, never offer to change them (`isExternal`), never put them into `ContextBuilder`. Messages quoting one are made `isLocalOnly` in `handlePostAssistantMessage`.
- They only warn, never block. No reminders for them, their own calendar does that.

### Voice, Siri, quota
- `SpeechInput` is on-device only (`requiresOnDeviceRecognition`); do not add a server fallback. System callbacks go through `nonisolated` helpers, otherwise the app crashes on the audio thread.
- `DONNAIntents` uses `DONNAApp.container`; German phrases are registered by `de.lproj/AppShortcuts.strings`.
- The free tier allows about 20 requests a day for the first model; `GeminiQuota` skips it for the rest of the day.

### Sky widget (B3)
- Target `DONNAWidget` (iOS + macOS). Code for both targets lives in `Shared/`; the widget never opens the database, it reads `sky.json` from the app group, written by `WidgetBridge`.
- The file holds completion times and theme colours only — never titles, the widget can sit on the lock screen.
- `DayPlan` / `day.json` is the second file: it does hold titles, for the „Was ansteht" widget and the countdown. Titles are `privacySensitive()`.
- `LiveActivities.sync` (iOS) schedules the countdown for the next two events with the iOS 26 start date; a finished one is removed the next time DONNA runs. See it in the simulator with `-donna_live YES` and `simctl io … screenshot --mask=black`.
- Widgets open `donna://<tab>`.
- Rule of the picture: nothing done is ever taken away (distant stars only grow), missed routines are not drawn, no numbers.
- App group IDs differ: Mac `TP4RP5VG9T.com.thieskleber.donna` (no profile needed), iOS `group.com.thieskleber.donna` (must be provisioned). Four entitlements files plus `SkySnapshot.appGroup` must stay in sync.
- macOS protects the group container: Terminal gets „Operation not permitted". Check the DEBUG line `WidgetBridge: stored …` instead.

### Database location
- Never use SwiftData's default location on the Mac: `default.store` is shared with every non-sandboxed SwiftData app, and the others drop DONNA's tables. `DONNAStore` gives DONNA its own file; iOS keeps the default.

### What Gemini may see
- The context is anonymised, but the last chat messages are sent as history. Every message DONNA builds from calendar data (briefing, overview, weekly summary, check-in) must be posted with `isLocalOnly: true`; `InternalAssistantClient` filters those out. Hints with buttons are local too.

### Weekly check-in (B4)
- `WeeklyCheckIn` holds the steps and wording (on-device, no Gemini); `InteractionOrchestrator.checkIn` holds the state, persisted for 24 h because the chat view is rebuilt on tab switches.
- „Ein andermal" must work at every step, unrelated requests leave the check-in, and changes only happen through the normal proposal card.
- A check-in ends after `WeeklyCheckIn.idleLimit` (6 h) without an answer, and being ill right now (`isIllNow`) leaves it. Otherwise it swallowed sentences of later days (found before the alpha).
- Coming back (`ReturnFlow`): the first start after five silent days posts only the welcome; warm sentences are answered on the device and do not repeat the question once it is open. „ist das zu viel?" is a question about the plan, not a call for a smaller week.

### Memory (B5)
- `MemoryNote` = JSON in a `Preference` with key prefix `memory_`. Stored only via `.rememberNotes` after an explicit yes at the end of a check-in, max. 40, shown and deletable in `LearnedProfileView`, never sent to Gemini.

### Persistence & undo
- Every CommandHandler mutation ends with `return persist()` — never `try? modelContext.save()` + `.success()`. `persist()` reports `.failure` and rolls back on a failed save.
- `CommandHandler.undoManager` is `DONNAUndoManager.shared`. Never create a `DONNAUndoManager()` per handler — handlers are created per call, the undo stack must outlive them.
- Undo is registered in `CommandHandler.execute`: every new **data** command needs an `undoLabel` and a `captureSnapshot` case (or sets `createdObject`/`createdSeries`). Chat and housekeeping commands return `nil` from `undoLabel` so they never overwrite the pending undo.
- Recurring events are materialised (one `CalendarEvent` per instance, shared `seriesID`, 12 weeks ahead) — views need no recurrence logic. `recurrenceRaw == nil` on an instance with a `seriesID` means the series has ended.

### Reminders
- `NotificationScheduler.rescheduleAll(modelContext:)` is the only place that schedules notifications (exception: the weekly nudge). It runs after every successful data command (inside `CommandHandler.execute`), after undo, on app start and when a notification setting changes — never schedule one from a view.
- What is sent and how it is worded lives in `NotificationPlanner` (pure, tested): reminders, morning/evening overview, routine follow-ups. Wording is hand-written and rotates by day; Apple's on-device model was tested for it on 15.12.2026 and rejected (repetitive). Max. 64 pending notifications per app — keep the planner's limits.
- `NotificationActionHandler` runs the „Erledigt" / „Heute nicht" buttons through CommandHandler.
- What the user entered always comes (25.12.2026): task reminders and appointments up to `farDays`; tasks without a time and birthdays are named by the morning for `morningDays`, then at 9:00 (`hasMorning`, `nineOClock`), never twice a day. Order within the limit (`plan`): „Muss sein“ on time 7 days → tasks/appointments 7 days → next 2 days (repeats 24 h) → „Muss sein“ to day 14 → to day 21 keeping `laterReserve` (10) → rest by date. „Muss sein“ must never crowd out the rest (`MustCrowdingTests`). Only routine reminders, follow-ups and evenings stop after `fullDays`.
- Task reminders: one per task, built only by `NotificationPlanner.taskReminder` (both `rescheduleAll` and `scheduleTaskReminder`). „In 1 Stunde“ is stored by `TaskLater` next to the due date (never in the sleep hours, lapses when the task changes); „Morgen“ is `updateTask` with undo. No counter of how often something was moved.

### Navigation (macOS)
- `NavigationSplitView` keeps the detail column's NavigationStack state across content swaps. Per-case `.id()` does not reset it, and driving the inner stack with an explicit `path` crashes (`AnyNavigationPath.Error.comparisonTypeMismatch`) when the column switches to a view without a matching `navigationDestination`. The split view is therefore re-created per tab via `.id(selectedTab)` in `ContentView` — keep it, and keep each tab's NavigationStack nested inside its own tab view.

### Build verification
After every set of changes:
```bash
xcodebuild -scheme DONNA -destination 'platform=macOS' build 2>&1 | tail -20
```
Fix all errors before reporting done.

### Tests (headless — prefer over screen control)
See `TESTING.md`. Once the `DONNATests` target exists: `xcodebuild test -scheme DONNA -destination 'platform=macOS'`.
Every logic change gets a test in `DONNATests/` with an in-memory `ModelContainer`. Screen control (computer use) only when a visual check is genuinely needed — it is expensive.

---

## Design System (`DesignSystem.swift` — `DS` namespace)

### Themes (since 25.11.)
The user picks a colour theme in Einstellungen → Erscheinungsbild: `DONNATheme` = Bernstein (default), Salbei, Ozean, Lavendel, Koralle, Graphit. Each theme defines accent + background + surface + elevated + bubble (dark mode only — the app forces `.dark`). `DONNAApp` rebuilds the view tree via `.id(themeRaw)` when the theme changes; the selected tab survives through `AppRouter.shared`.

### Colors
| Token | Source | Usage |
|-------|--------|-------|
| `DS.Colors.warmAccent` (alias `accent`) | theme accent | Buttons, active chips, sidebar active state, toggles, links |
| `DS.Colors.onAccent` | fixed `#15110E` | Text/icons on accent fills — never `.white` |
| `DS.Colors.appBackground` / `backgroundPrimary` | theme background | Tab backgrounds |
| `DS.Colors.backgroundSecondary` | theme surface | Cards, sidebar |
| `DS.Colors.backgroundTertiary` | theme elevated | Proposal card, composer |
| `DS.Colors.donnaBubbleBg` | theme bubble | DONNA chat bubble |
| `textPrimary/Secondary/Tertiary`, `destructive`, `success`, `separator` | asset catalog | unchanged |

### Identity rules
- Headings (`DS.Typography.title/heading/subheading`) are **serif**; body stays sans
- Sidebar shows the „Donna." wordmark (serif + accent dot), German tab names
- Chat bubbles: speech-bubble corners (tight corner on the speaker's side); DONNA's bubbles carry a thin accent rule; badges are small caps in accent
- Composer is a themed capsule with the send button inside
- iPhone tab order: Kalender, Aufgaben, DONNA, Routinen, Mehr; on the Mac DONNA comes first

### Shared parts (since 15.12.) — use these, never system styles
- Buttons: `.buttonStyle(.donna)` (main action), `.donna(.secondary)`, `.donna(.destructive)`. Never `.bordered` / `.borderedProminent`. Capsule = action, `ChoiceChip` / `ChipRow` = choice
- Every editor is an `EditorSheet` with `EditorTitleField` → `EditorSection("Wann")` → … → `EditorNotesField`; „DONNA fragen" and delete come from the frame
- Headings above groups: `DonnaSectionHeader`; empty lists: `DonnaEmptyState`; settings-like pages: `Form { … }.donnaForm()` with `.donnaTitle(…)`; tappable settings row: `SettingsAction`
- Toggles and date pickers get label left / control right from `.donnaRows()` (EditorSheet sets it); on the Mac they are checkboxes next to the label otherwise
- Calendar blocks share `DayView.block`: quiet surface + coloured edge (events accent, routines area colour)
- An open proposal is a card at the end of the chat, never a bubble as well
- `AppleLocale` is set to de_DE in `DONNAApp.init`, because Mac pickers ignore the environment's locale
- Look at every screen: iPhone simulator with `-donna_demo YES …`; Mac without screen access via `-donna_snapshot /path.png` (sidebar stays white there, that is the capture, not the app). More options: `-donna_mode Woche`, `-donna_empty YES`, `-donna_sheet eventEdit|taskEdit|routineEdit|routineDetail|profile`
- The conversation (`InteractionOrchestrator`, running request) lives in `ChatSession.shared`, never in `@State` of ChatView: the Mac rebuilds the view on every tab switch and an open proposal was lost
- New entries start at `Date.suggestedStart(on:)` (never at night)
- Rows with a check circle are two buttons side by side, never a button inside a button
- Debug section in the settings: launch with `-donna_debug YES`
- Settings have five groups (Schlaf, Mitteilungen, Aussehen, Andere Kalender, Daten) plus the Gemini key. The hint switches and „Eigene Sportarten" live in „Was DONNA weiß". No „Speicher" page; `DataLifecycleManager` reads its stored values on its own.
- After a passing Gemini failure (timeout, offline, 5xx, 429 without the daily limit) the chat offers „Nochmal versuchen“ (`offerRetry`); it sends the same sentence without posting it again.

### Rules
- All sheets: plain `VStack`, no `Form`/`Section`/`List` (Settings itself is a `.formStyle(.grouped)` Form)
- Title fields: `.title2.weight(.semibold)` + bottom divider
- Never hard-code a brand colour — always `DS.Colors.*`, so themes keep working

---

## File Map (complete)

| File | Purpose |
|------|---------|
| `CommandHandler.swift` | Executes all state mutations — single source of truth |
| `InteractionOrchestrator.swift` | Manages DONNA chat session, state machine, calls Gemini |
| `InternalAssistantClient.swift` | DONNA's chat prompt, history filter, tag reconstruction |
| `AssistantModel.swift` | `AssistantModel` protocol, Gemini and Apple implementation, `ModelChoice` |
| `EntryTalk.swift` / `EntryChange.swift` | Changing existing entries by talking: find, read, propose |
| `ExternalResearchClient.swift` | Gemini client for research (isolated, no personal context) |
| `ResponseParser.swift` | Validates and parses Gemini output against contract |
| `ContextBuilder.swift` | Builds anonymised context snapshot for Gemini |
| `KeychainHelper.swift` | Secure API key storage |
| `Task.swift` | `DONNATask` model (class named DONNATask to avoid Swift.Task conflict) |
| `CalendarEvent.swift` | Calendar event model — includes `isAnnual`, `notes`, `isLocked`. No stored all-day flag: all-day/annual events are stored as 00:00–23:59 and detected via the computed `spansWholeDay` |
| `Routine.swift` | Routine model |
| `RoutineOccurrence.swift` | Individual routine occurrence |
| `ChatMessage.swift` | Persisted chat message model |
| `DesignSystem.swift` | `DONNATheme` + all colour tokens, spacing, typography — use `DS.Colors.*` everywhere |
| `ContentView.swift` | Root view + macOS sidebar (min 180pt, custom buttons with `.contentShape(Rectangle())`) |
| `ChatView.swift` | DONNA chat UI — `ChatMessageList` is a separate child view (prevents SwiftData freeze) |
| `MessageBubble.swift` | Chat bubble — speech-bubble shape; DONNA: `donnaBubbleBg` + accent rule, user: `warmAccent` + `onAccent` |
| `CalendarView.swift` | Calendar with Day/Week/Month views |
| `DayView.swift` | Day view — all-day banner on top; timed events + routines in side-by-side lanes (warmAccent left bar for events) |
| `DayTimelineLayout.swift` | Pure lane/column layout for overlapping timeline items |
| `EventEditorSheet.swift` | Create and edit events in one sheet |
| `Components.swift` | Shared buttons, headers, empty state, rows |
| `TaskListView.swift` | Task list — completion circle button, priority color bars |
| `EditorSheet.swift` | Shared frame and parts of all editors, `AskDonnaButton` |
| `TaskEditorSheet.swift` / `RoutineEditorSheet.swift` | Create and edit in one sheet |
| `RoutineDetailView.swift` | One routine: today, history, pause, edit |
| `AppRouter.swift` | Selected tab, chat subject, where a notification leads |
| `DONNABackup.swift` | Export format, import, daily backup |
| `DailySettingsSections.swift` | Settings: sleep, notifications (with test), backup |
| `DemoData.swift` | Example data for `-donna_demo` |
| `RoutineListView.swift` | Routine list — uses CommandHandler for complete/skip |
| `SettingsView.swift` | Settings — toggles with warmAccent, switch style for science rules |
| `ProactiveMonitor.swift` | Monitors for conflicts, missed routines, sleep patterns |
| `ConflictDetector.swift` | Checks overlaps and sleep window violations |
| `NotificationPlanner.swift` | Decides which notifications are sent in the next 7 days and their wording |
| `NotificationActionHandler.swift` | Notification buttons + foreground display |
| `ToneFilter.swift` | On-device check for guilt/pressure in replies (Mac only, fail-open) |
| `WeeklyCheckIn.swift` | Weekly review as a guided conversation: steps, wording, adjustments |
| `MemoryNote.swift` | What DONNA remembers from check-ins |
| `WidgetBridge.swift` | Writes the widget's data file after every change |
| `Shared/SkySnapshot.swift`, `Shared/SkyView.swift` | Widget data, star positions, drawing |
| `DONNAWidget/DONNAWidget.swift` | Widget timeline and sizes |
| `QuickReplyBar.swift` | Tappable answers above the composer |
| `TestEnvironment.swift` | Keeps test runs away from the real database and notifications |
| `ScienceEngine.swift` | Science rules (sport, sleep, learning, general) |
| `RoutineScheduler.swift` | Generates RoutineOccurrences |
| `UndoManager.swift` | One-level undo: snapshots, restore incl. re-insert of deleted objects; `@Observable` for the toast |
| `UndoToastView.swift` | „Termin gelöscht · Rückgängig" banner (bottom, 8s) |
| `WeeklySummary.swift` | `ProactiveMonitor` extension — Sunday Wochenrückblick |
| `ProposalDraft.swift` | Editable view of `[PROPOSAL_DATA]` for the card's „Ändern" editor |
| `OverviewAnswers.swift` | On-device answers to „Was steht heute / diese Woche an?" (never sent to Gemini) |

---

## Event Creation — What DONNA Understands via Chat
- Title + time given → direct `[PROPOSAL]`, 1h default duration
- Time given, no title → `[CLARIFICATION]` asks for title
- Title given, no time → `[CLARIFICATION]` asks for time
- Explicit end time ("19-21 Uhr") → use directly, never ask
- Duration given ("2 Stunden") → calculate end time
- "ganztägig" / "den ganzen Tag" → `allDay: true`
- "gesperrt" / "nicht verschiebbar" / "fix" → `isLocked: true`
- "Geburtstag" / "Jahrestag" / "jedes Jahr" → `isAnnual: true` (auto-sets allDay + locked)
- "mit 30 Minuten Vorbereitung" → `prepMinutes`; exams/interviews/presentations get 30 min proposed automatically
- "jeden Dienstag" / "wöchentlich" → `recurrence: "weekly"`, "alle zwei Wochen" → `"biweekly"` → `.createEventSeries`
- Notes/context provided → passed as `notes` field

---

## Workflow Preferences
- Fix one thing at a time — don't refactor unrelated code
- Run build after every change, report errors immediately
- If a fix requires touching more than 3 files, pause and confirm with the user first
- Prefer `async/await` over completion handlers
- No `print()` statements in production code — use `#if DEBUG` for debug output
- When in doubt about intent: ask one short question, don't guess and implement
- Use `/donna-fix` for build errors, `/donna-debug <description>` for bugs

---

## What NOT to Do
- Do not re-enable CloudKit or push notifications without being asked
- Do not merge InternalAssistantClient and ExternalResearchClient
- Do not bypass CommandHandler for state changes
- Do not add `SWIFT_DEFAULT_ACTOR_ISOLATION` to build settings
- Do not hardcode or log the Gemini API key
- Do not use `Form`, `Section`, or `List` in sheets — plain VStack only
