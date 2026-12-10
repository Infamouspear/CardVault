# 0.2.2 local prototype verification — December 9, 2026

- Flutter analysis: no issues.
- Full acceptance suite: **87 tests passed**, including opt-in checks using the user's local Workshop file and a fresh isolated copy of the existing schema-5 vault.
- Migration: every pre-existing table row compared unchanged after schema-6 migration of that copy. Foreign-key checks passed. The live vault was only opened read-only to create the copy; it was not migrated or reset.
- Actual source: 2,916 card instances, 1,264 simulator identities, seven conflicting set-label associations, all instances with in-bounds contextual sheet mappings. Source byte SHA-256 matched stored provenance. Private prototype SQLite integrity check passed and data survived reopening.
- Synthetic regression checks: catalog imports never create ownership, edits preserve notes/quantities, imports reject conflicting or stale previews, manual matching is explicit, and simulator imports preserve existing purchases/physical quantities. Full backup/restore includes simulator metadata, creator associations, private details and user-supplied local images.
- UI: normal collection, manual catalog workflow and simulator search/details tested at 320-pixel and desktop widths. Existing navigation/statistics/updater tests passed.
- Windows release build and per-user installer built successfully. Standalone executable opened the isolated prototype vault and acknowledged version **0.2.2**, schema **6**. Test process then closed; installed user application was not replaced.
- Android release APK built with application ID `com.cardvault.cardvault`, version **0.2.2**, versionCode **13**. APK signature verified and certificate compared equal to the prior release APK. Android native runtime installation was not performed in this cycle.
- Installer/APK hashes written to local `dist/SHA256SUMS-0.2.2.txt`. Build artifacts, local source JSON and private databases are excluded from Git. Nothing was pushed or published during this prototype cycle.

The application version is 0.2.2 because 0.2.1 already contains the Windows updater repair. Imported simulator identities are source-checked records, not verified physical printings or proof of complete set coverage. Artwork download/cropping is not enabled; only mapping references are stored.
