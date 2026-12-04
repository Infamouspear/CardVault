# CardVault — MTG & vCard Collector

An offline Flutter tracker for Windows and Android, using The Collector theme. V0.1.0 and MTG V0.1.1 are preserved. The collection tracker includes vCard logging, shared Collector interfaces and verified updates from Infamouspear/CardVault.

## Open the app

Close older CardVault windows. In the sibling `CardVault-Windows-0.1.2-parity` folder, double-click **cardvault.exe**. Keep the whole folder together. No PowerShell command, Flutter process or emulator is required.

Use the game selector alongside the MTG page heading to choose **vCard**. Both games use the same page selector, Windows sidebar and Android navigation. The pinned game menu in the sidebar/mobile header also switches games. Open Settings through the shared navigation for backups.

The sibling `CardVault-0.1.2-parity-android-test.apk` is a development-signed Android APK, version code 6, with the same application ID and development signing as the preceding builds. Official Windows installers and compatible signed release APKs are published at https://github.com/Infamouspear/CardVault/releases. Clean-machine Windows and physical Android acceptance testing remain necessary.

## UI parity patch

MTG and vCard now render through `VaultShell`: the same Collector branding, Dashboard header, visible game selector, gold Add Booster action, responsive sidebar/mobile navigation and page spacing. Existing common pages map to their counterparts when switching games; vCard Collection and Boxes map to the MTG Dashboard because MTG does not yet have those pages. Settings maps correctly in both directions.

Both booster forms share `BoosterPanels`, `PullCounter`, `OpeningDateButton`, `TrackerPriceInput`, `CollectorNotes` and `BoosterSaveControls`. Details and pulls sit side by side at 850px content width and above; narrower layouts stack them. All twelve vCard classifications have the MTG minus/count/plus controls, clamped from zero to 9,999. Typed counts remain an optional keyboard shortcut; no manual typing is needed.

Save validates and writes to SQLite, confirms success and returns to History for new inline openings. Save & Add Another stays on the same form, preserving game, set, edition, booster type, box association and independent price. It clears pull counts, gold status and notes and uses today's opening date. In-flight submissions are guarded and controls are disabled. Failed writes retain the form.

Dashboard statistics use the same `StatCard` and balanced `StatGrid`. Both charts use `DistributionBar`; the vCard denominator includes only recorded opening counts, not individual ownership. Show zero-count classifications can reveal every classification. Set/date filters share `OpeningFilters`, and vCard retains search and sorting. Recent openings share `RecentOpening` through the MTG adapter and vCard configuration, including known price, gold state and classification counts. View/edit/delete remain available through the saved history.

Schema 4, backup format 3, application identities, local IDs and purchase-box calculations are unchanged. No new storage or migration was introduced. The UI patch introduced no catalog work. The subsequent 0.1.3 updater implementation is documented below.

## vCard workflow

1. In **Boxes**, register your actual set, edition, pack count, purchase date and optional total price. No pack count is assumed.
2. In **Add Booster**, enter one opening. Select the same set/edition as its box to associate it. Linked packs have no second purchase price. Use **Save & Add Another** for successive packs.
3. Select the gold-pack indicator where appropriate. Count each physical card once under the printed vCard classification; use Unclassified when uncertain.
4. In **Collection**, add individual cards, creator, collector number, classification, edition, finish, artwork variant and quantity. Optional opening links associate pulls with their pack and inherit its cost. A separate card purchase can have its own price when no opening is linked.
5. Record promotional toppers as individual cards with Box Topper classification. They do not consume a pack.
6. Use a shared **Group alternate versions** label for alternate versions of the same card when names/numbers differ. Otherwise the exact set, name, creator and collector number identify the base card. Edition, finish, variant and classification distinguish versions.
7. **History** searches, filters, sorts, views, edits and deletes saved openings, purchases and card records. To delete a linked parent, first unlink or delete its children; no ownership record is silently discarded.

Divine Chaos and Fractured Paradox appear first in the set list, followed by Rising Stars and Awakened Worlds. Custom/future sets are supported without changing the schema. Edition, finish and variant descriptions are entered as printed; none are invented.

## Statistics and accounting

- Games remain separate. MTG keeps its existing dashboard, history, searchable Scryfall set metadata and C/U/R/M/L/T/F behavior.
- vCard shows packs, purchased boxes, known spending, individual cards owned, unique base cards, distinct versions, duplicate copies, recent openings and opening classification totals.
- A box is charged once. Its linked openings and their linked card pulls never add another charge. Standalone packs and separately purchased cards contribute their own optional prices.
- Prices are stored in integer cents, preserving unknown versus zero. Effective box cost per pack is displayed as an average; rounding never changes purchase totals.
- Opened/remaining pack counts come from saved associations. Over-opening or reducing a box below its already opened count is rejected transactionally.
- Individual ownership quantities and pack classification counts are different views; they are never added together as a collection total.
- Set/date filters apply to each record's own purchase/opening date. A box purchased outside a date range does not become spending inside that range just because one of its packs was opened then.
- Duplicate copies mean total quantity minus distinct versions. Completion and missing cards are unavailable until a sufficiently complete verified checklist exists.

## Catalog and artwork status

The initial gallery browses saved ownership records offline and groups alternate versions. Metadata is visibly labeled **Manual**. There are no fabricated catalog records, artwork or completion percentages. Therefore missing cards cannot yet be displayed or grayscaled.

Research found official public browsing pages, but did not establish a documented public API or authorization to redistribute a complete checklist/artwork. No protected artwork or individual card database was scraped or bundled. vCard tracking works immediately with manual data.

Primary research sources:

- [Official set overview](https://www.vcardtcg.com/cards): the four supported sets.
- [Divine Chaos gallery](https://www.vcardtcg.com/cards/divine-chaos) and [Awakened Worlds gallery](https://www.vcardtcg.com/cards/awakened-worlds?type=support): official classification labels used in the form. These combine rarity and card type, not a guaranteed per-set complete rarity schema.
- [Fractured Paradox set page](https://www.vcardtcg.com/sets/fractured-paradox): verifies Paradox alternate-art cards. No variants are inferred for an individual card.

Authorized catalog importing, card artwork caching, catalog search, verified completion denominators and missing-card rendering remain catalog work. Stable local record IDs and nullable catalog/variant reference fields keep ownership independent of a future catalog. Verified external IDs are intentionally rejected until an authorized importer is implemented.

## Storage, migrations and backups

Schema **4** adds `game_records` and its game/kind index. The schema-3 MTG entries and set catalog are not rewritten. A typed model serializes game records; the repository validates their full association graph before transactional writes. Existing sequential migrations remain available for older databases. A future game can reuse the record framework and UI patterns; the supported-game registry/validation can expand in a subsequent migration.

Game IDs are explicit; MTG legacy storage remains behind its existing repository while vCard uses the shared box/opening/card repository. Local IDs persist through edits, restarts and backup/restore. Ownership and user-entered metadata do not depend on an online catalog.

Settings exports JSON backup format **3**, containing MTG entries, cached MTG set metadata, preferences and all multi-TCG records. Restore validates the whole file and associations, asks before replacing **all games**, and saves a recovery snapshot before any destructive write. Failures roll back the transaction. The recovery location is displayed after success. Older supported backups import with empty vCard data and missing L/T counters defaulted to zero; restoring one therefore replaces the current vCard collection with an empty collection, as stated in the confirmation.

Limits: 50 MB JSON, 100,000 MTG openings, 100,000 multi-TCG records, 20,000 catalog sets. Raw SQLite file import is not supported. The application-data location and Windows/Android identities are unchanged. The live user database was not modified while developing this update. First launch performs migration; older application builds cannot open schema 4 afterward.

## Validation and release status

47 automated tests pass, covering the previous MTG tracker and new graph/accounting, migration, restart, ownership, duplicate, backup, form-save and responsive-layout behavior. See [VALIDATION.md](VALIDATION.md). The screen checks include 320px mobile and 150% text at 390px.

Official updates use **Infamouspear/CardVault** exclusively. Settings contains installed/latest versions, release notes, automatic check preferences, verified download progress, cancellation and installation controls. Stable semantic versions are compared numerically; equal/older versions and prereleases are not offered.

Windows uses the per-user Inno Setup installer (stable AppId `C267CC8C-704A-4C5A-9358-B3FD41C310A3`). Default binaries live under `%LOCALAPPDATA%/Programs/CardVault`; the existing data remains `%APPDATA%/com.cardvault/CardVault/cardvault.sqlite`. The actual running executable's installation directory is preserved on in-app updates, including earlier portable installations. App-local Visual C++ runtime DLLs are packaged. No administrator prompt is requested, and no uninstall/data-directory deletion is performed.

A separate updater verifies the GitHub SHA-256 again, waits for CardVault to close, snapshots the old installation, runs the installer and waits for the relaunched app to acknowledge opening both games' database. Failure restores app files and the pre-update database snapshot and relaunches the previous version. Recovery files and the installer log stay under the external data directory's `updates` folder. Windows binaries/installers are not Authenticode-signed; Windows may display the publisher as unknown. GitHub's per-asset SHA-256 digest and exact canonical release URL are required before installation.

Android keeps `com.cardvault.cardvault` and the existing signing certificate so the release APK can upgrade earlier test installations without uninstalling. Signing credentials are encrypted GitHub secrets, never source files. The app validates package ID, strictly higher version code and the installed certificate before using a narrowly scoped FileProvider to open Android's own installation confirmation. Unknown-source permission is granted through Android Settings when required. Installation is never silent.

Before a schema upgrade, CardVault creates and verifies a complete logical SQLite snapshot from the source transaction. Backup failure blocks migration. Schema remains 4 in this update; collection JSON backups remain format 3. Update preferences live in a separate external file and survive replacement of application binaries.

The repository's `.github/workflows/release.yml` builds/tests Windows, packages an installer plus runtime, builds and verifies the compatible signed Android release APK, then publishes both with checksums and versioned release notes. A missing signing secret or incorrect certificate blocks publication. Tags must match pubspec versions. `workflow_dispatch` builds artifacts without publishing a stable release. Do not replace the established Android key with a new key.

For update verification only, `--vault-path=<absolute path>` points the app at a separate SQLite copy. Normal launches retain the original app-data path. The Windows helper uses `--update-ack` to confirm a successful relaunch; acknowledgements are restricted to the vault's update directory. Private QA vaults and signing files are excluded from this repository.

For development, use `flutter pub get`, `flutter test`, `flutter analyze`, `flutter run -d windows` in this project folder. On this machine Flutter is installed in `C:/src/flutter`.

Earlier V0.1.1 implementation notes and historical checks are archived in [V0.1.1-NOTES.md](V0.1.1-NOTES.md). Screenshots in the sibling screenshots directory predate vCard and are not acceptance evidence for this build.
