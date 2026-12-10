# V0.2.1 — Windows updater repair

- Reproduced the failure: normal Dart process launch passes PowerShell arguments; detached and detached-with-stdio launches fail to run the marker script on the affected Windows machine.
- Replaced the detached Dart launch with a normal bootstrap and native PowerShell worker handoff. The app requires a versioned startup receipt before closing.
- 71 automated tests pass and analysis is clean. Native tests exercise paths with spaces/apostrophes, waiting for the caller before file changes, and checksum failure while the caller stays running.
- Complete installer handoff from the affected 0.1.6 installation to 0.2.1 succeeds and relaunches. A fresh integrity-checked SQLite backup was created first. All original booster and purchase/history rows match their pre-update fingerprints; migrated database integrity is OK.
- Updater transcript and per-attempt startup result files provide diagnostics; the original checksum, rollback and post-relaunch acknowledgement remain intact.

---

# V0.2.0 — Current validation

- Source analysis: no issues before packaging.
- All **69 automated tests pass** in [GitHub Actions run 48233238232](https://github.com/Infamouspear/CardVault/actions/runs/48233238232), including the existing 54 tracker/updater tests. Collection tests additionally cover v4 migration/recovery snapshots, exact identity/printing/finish ownership, safe refresh, CSV atomicity/idempotency, normalized backup/restore, legacy purchase-price edits, cross-game links, quantity correction, image caching and completion rules.
- Responsive gallery/detail/manual-entry checks: 320 px with 150% text and 1100 px desktop. Cross-game navigation from Collection is included in parity coverage.
- Live Scryfall: historical Lightning Bolt (LEA #161) search matches exact printing lookup; Delver of Secrets yields two face images; Alpha returns 295 complete printing/finish records; a 138,636-byte full-card image caches locally.
- Native Windows QA: isolated schema-4 fixture migrates to schema 5, preserves exact original MTG booster and vCard purchase/box/opening/card rows, and retains opening links. Shared vCard gallery changes ownership from 4 to 5 through native +/Save controls. Read-only inspection after close confirms persistence. Real user data was not opened.
- Missing MTG artwork is unaltered, per Scryfall policy. Neutral frame and Missing label replace the originally requested grayscale transformation.
- CI builds and packages the Windows installer and Android APK successfully. Downloaded artifact ZIP digests match GitHub's artifact digests. Independent local APK verification confirms package `com.cardvault.cardvault`, version `0.2.0`, build `11`, and the same signing certificate as the prior 0.1.6 release.
- Native Android API-35 emulator: installed signed 0.1.6/build 10, restored a synthetic schema-4 backup through the native file picker, then upgraded in place to signed 0.2.0/build 11. Android retained UID 10209. MTG history and vCard purchase, box, opening and card rows stayed byte-for-byte equivalent at the JSON field level, including prices and associations.
- Android ownership +/Save changes 4 copies to 5; restart retains the change. Native backup export produces format 4/schema 5 with exact edition, finish, collector number and original opening link. Comparing the export with the pre-upgrade fixture confirms that aggregate booster counts created no individual cards.
- Android live Scryfall search finds Lightning Bolt, LEA #161. Its original full-card artwork and artist attribution load; saving one nonfoil copy persists through restart and appears in the shared gallery.
- Android APK installation was exercised using the standard SDK in-place install command, without uninstalling or bypassing signature checks. Physical-device touchscreen and user-confirmed package-installer prompts remain device acceptance checks; no Windows or Android security prompt was bypassed.
- vCard authorized automatic catalog import remains intentionally unavailable; manual/CSV records never claim verified completion.

The entries below are historical milestone notes and do not describe the current catalog, schema or updater status.

---

# V0.1.1 focused validation checklist



## Completed automated checks



- [x] Analysis: no issues.

- [x] All 33 tests pass.

- [x] SQLite file survives close/reopen and retains entries.

- [x] Unknown versus zero-dollar prices and exact cent arithmetic.

- [x] Database and domain validation of invalid values.

- [x] Inclusive date/set filtering, text search, deterministic sorting and unknown-price ordering.

- [x] Edit/delete persistence, updated card/spending totals and filter membership.

- [x] Edit and confirmed delete update visible dashboard totals; cancelling delete preserves the opening.

- [x] Save failure retains form values and permits retry.

- [x] 5,000-entry statistics/search.

- [x] Populated screens at 2560, 1440, 800, 390 and 320px widths without reported overflow.

- [x] 150% text, long set names and large values at desktop and phone widths.

- [x] Tall-window page headings stay aligned near the top.



## Completed native smoke checks



- [x] Packaged Windows Release executable opens independently without an emulator or Flutter run process.

- [x] Dashboard, Add Booster, History and Settings navigation inspected on Windows.

- [x] Windows 1280×720-style window and maximized layout inspected.

- [x] Storage path matches the existing Windows application-support location; schema-1 history is preserved by the schema-2 migration.

- [x] Android debug APK compiles, installs and runs in a Pixel 9 API 35 emulator.

- [x] Android bottom navigation and stacked form inspected.

- [x] QA-only Android form entry persists across restart and APK replacement.

- [x] Emulator persisted totals checked: 1 pack; C1/U0/R1/M1; foil1; 3 total cards; unknown price.



## Hands-on acceptance before closing this checkpoint



Use your own intended entries or a separate test vault, never insert fictional entries into your collection just to fill the dashboard.



- [ ] Windows: log openings across several sets and dates with known, zero and unknown prices; restart and verify.

- [ ] Check spending, rarity totals, foil subset and recent openings against those entries.

- [ ] Apply/clear date and set filters; check inclusive boundary dates and empty results.

- [ ] Search notes and booster types; exercise each sort and multiple History pages.

- [ ] View a long note; edit set/date/price/counts; verify the entry moves between filter results correctly.

- [ ] Cancel and confirm deletion; restart and check recalculated totals.

- [ ] Use keyboard-only navigation, visible focus, dropdowns and date dialogs.

- [ ] Resize Windows and inspect at 100%, 125%, 150% and 200% display scaling, including multi-monitor movement.

- [ ] Android: keyboard open, date picker, custom set name, long notes, counters and Save remain reachable by scrolling.

- [ ] Check TalkBack/screen-reader announcements and touch targets on a physical Android device.

- [ ] Inspect Windows icon at 16/24/32px and Android adaptive icon under several launcher masks.



## Explicit limits



Physical Android hardware and exhaustive Windows DPI/accessibility testing are not yet complete. Android build is debug-signed. Public installer/signing/updater, backup/restore hardening, clean-machine runtime installation and production update failure recovery remain V0.1.2 tasks. Exact metallic logo artwork needs source assets/refinement.



One temporary QA opening remains only in the test emulator and is labeled `QA-ONLY-emulator-test`. It is not part of the app binaries or the real Windows vault.





## V0.1.1 build 3 catalog checks



- [x] Live Dart `/sets` request validates 1,066 sets; no card endpoints are called.

- [x] Bundled snapshot contains Alpha/Beta/Unlimited and current sets; case-insensitive name/code search is local.

- [x] New database seeds the full catalog offline; existing cache reopens without needing the bundle/network.

- [x] Populated schema-1 database upgrades to schema 2 without rewriting historical names, amounts, counts, notes or timestamps.

- [x] Exact-name and known alias linking; conflicting codes/unmatched names remain unresolved; explicit custom records remain custom.

- [x] Concurrent refresh coalescing, seven-day refresh gating, manual cooldown, Retry-After, ETag/304 handling and persisted automatic-update preference.

- [x] Invalid/partial/conflicting refresh responses preserve the old cache and records.

- [x] Compact picker at 320/390/1000px, keyboard open, 150% text, historical selection by stable UUID/code, and offline custom entry.

- [x] All earlier Core Tracker regression checks continue to pass; source analysis is clean.

- [ ] Open the new Windows catalog package, check Settings catalog count, search LEA and a current set code, then save a real opening.

- [ ] Check existing unmatched names and explicitly select a catalog set where appropriate; verify the rest of each opening is unchanged.

- [ ] Disable automatic catalog updates, restart and confirm preference retention; test refresh failure while offline.

- [ ] Verify the updated Android catalog APK on a physical device. Prior emulator checks describe the pre-catalog build, not a new emulator acceptance pass.



## V0.1.1 build 4 L/T and backup checks

- [x] Both new counters accept zero and persist as integers.
- [x] L contributes to playable cards; T remains separate; F overlaps without increasing either total.
- [x] U/R land counts are never inferred again as L; the form explains mutually exclusive classification.
- [x] Foil basics and foil tokens are valid; foil counts exceeding all items are rejected.
- [x] Existing schema-2 fields, timestamps, catalog links/preferences survive migration; new counts default to zero; foreign-key check passes.
- [x] L/T additions, edits, deletion, filtered totals, History and responsive/150% text layouts pass.
- [x] Backup round-trip preserves L/T, prices, text and statistics; old backup omissions become zero.
- [x] Invalid/current-missing-counter/future backups are rejected before replacement.
- [x] Recovery-copy write failure prevents replacement; mid-restore SQL failure rolls back all inserted/deleted entries.
- [x] Restore cancellation preserves current history; confirmed restore invokes UI refresh and displays recovery location.
- [x] All 33 tests pass; source analysis is clean.
- [ ] In the updated Windows app, log a real pack with L/T and verify its totals after restart.
- [ ] Exercise native Save As/Open dialogs on Windows and Android, including cancellation and a user-selected folder.
- [ ] Export a real backup, restore it after confirming replacement, and verify the saved recovery copy and refreshed totals.

Native screenshots retained in outputs/screenshots are from earlier visual builds, not this new counter revision.


## V0.1.2 build 5 — vCard early access

- [x] All 42 automated tests pass; previous MTG functionality stays covered.
- [x] Schema 3 to 4 migration preserves exact existing MTG rows; owned cards survive reopening SQLite.
- [x] Separate game queries and spending; no extra cost from linked packs or linked card pulls.
- [x] Unknown and zero prices remain distinct; box capacity, cross-game/set/edition links and unsafe parent edits/deletions are rejected.
- [x] Ownership, versions, duplicates and classification totals use saved records.
- [x] All-game backup round-trip preserves box/opening/card links and quantities; corrupt graphs and missing current-schema data are rejected.
- [x] Manual card-save workflow preserves entered metadata without invented catalog IDs.
- [x] Save & Add Another writes distinct single-pack IDs and resets counts.
- [x] Dashboard, history, collection, boxes and logging screens fit 320px and desktop; 390px checks include 150% text.
- [ ] Native Windows hands-on test with real box/opening/card records, restart and backup dialogs.
- [ ] Physical Android install/upgrade and native file-dialog acceptance.
- [ ] Authorized catalog/checklist/artwork integration and verification; completion stays unavailable meanwhile.
- [ ] GitHub app updater, installer and production signing/distribution (not configured in the inherited code).

The new widget tests use saved synthetic QA records, never user collection data. Existing screenshots predate this build. Build commands and package verification are recorded separately; a successful build alone is not a native device acceptance test.


## V0.1.2 build 6 — UI consolidation and feature parity

- [x] All 47 tests pass; source analysis reports no issues.
- [x] MTG and vCard use the same shell, navigation, branding, headings, selector and Add Booster action.
- [x] Shared desktop two-column booster panels and stacked mobile panels.
- [x] All twelve vCard minus/plus counters default to zero, clamp at zero and retain state through other fields.
- [x] Save & Add Another retains metadata, clears pulls/gold/notes, writes distinct pack IDs and suppresses duplicate in-flight submissions.
- [x] Box association survives successive saves; purchase spending remains counted once.
- [x] Shared statistic cards, balanced grids, distribution bars and recent-opening rows.
- [x] vCard chart uses four recorded pulls in the QA fixture even when individual ownership is fifty cards.
- [x] Game switching maps Dashboard/Add Booster/History/Settings consistently and uses a visible pinned game menu.
- [x] Previous MTG edit/delete/recalculation, vCard accounting, migrations, restart persistence and backup/restore regressions pass unchanged.
- [x] Narrow/desktop layouts and 150% text tests pass, including compact Windows navigation.
- [ ] Native Windows visual/interaction acceptance of the new package, with real saved records.
- [ ] Physical Android install/upgrade and touchscreen acceptance.

Database schema 4 and backup format 3 are unchanged. No live user database was opened during this patch. Earlier screenshots show older interfaces; they are not screenshots of this patch.
