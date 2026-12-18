# 0.2.4 — Card inspection and variant ownership

Add the Collector inspection viewer, direct ownership from imported vCard identities, independent edition/finish quantities, filtered previous/next navigation, and local TTS artwork cropping. Add source-verified metadata imports, provisional completion and schema-7/backup-6 preservation. See [details](docs/card-inspection.md).

# 0.2.3 — Purchased box selection

Add First Edition/Limited Edition choices and matching box filters. Replace internal-ID labels with readable box details and remaining packs. Selecting a box copies its saved edition and preserves purchase accounting. See [release notes](releases/v0.2.3.md).

# 0.2.2 — Local vCard catalogs and simulator importer

See [release notes](releases/v0.2.2.md). Add a local-only Tabletop Simulator importer and searchable identity gallery, provenance and conflict reporting, physical catalog CSV/JSON preview, explicit manual matching, personal notes and portable local artwork. Schema 6 / backup format 5 preserve prior collection and purchase data. Official scraping and automatic artwork downloads remain disabled; no proprietary source catalog is bundled.

# 0.2.1 — Windows updater repair

See [release notes](releases/v0.2.1.md). Fix detached PowerShell argument loss, confirm worker startup before closing, and retain diagnostic logs and data recovery.

# 0.2.0 — Individual Card Database & Collection Foundation

See [release notes](releases/v0.2.0.md) and [README](README.md). Adds normalized, game-aware collection ownership, MTG Scryfall identification and checklists, manual/CSV vCard collection, shared gallery, and migration-safe backup format 4. Existing boosters, purchases and updater remain intact.

# 0.1.1 — The Collector



- Add real one-booster logging with set/custom-set selection, booster types, local calendar dates, exact optional USD prices, rarity/foil counts and notes.

- Add filtered dashboard totals, price coverage, rarity distribution and recent openings from SQLite.

- Add paginated searchable/filterable/sortable History, details, editing and confirmed deletion with recalculation.

- Introduce Collector theme tokens, shared components, offline serif branding, CV vector emblem and Windows/Android icons.

- Preserve schema version 1, stored history, package identity and Windows database location.

- Add persistence, calculations, interaction, failure-recovery, layout and text-scaling regression checks.



Release infrastructure remains scoped to 0.1.2.





## V0.1.1 build 3 — Complete set catalog



- Replace the recent-set dropdown with local name/code search across all 1,066 Scryfall sets in the bundled snapshot.

- Cache set metadata in SQLite; add safe manual/weekly refresh with failure retention and configurable automatic updates.

- Add stable Scryfall UUID references and conservative, lossless linking of legacy names through an additive schema-2 migration.

- Retain custom entry, existing history and application identity; no individual-card data is downloaded.

- Extend tests to 25, covering migration, offline fallback, update safeguards and compact keyboard/large-text layouts.



## V0.1.1 build 4 — L/T counters and manual backup/restore

- Add Basic Land (L) and Token / Other (T) to logging, editing, History and details.
- Include L in playable totals/distribution; show T separately; retain overlapping foil counts across all recorded items.
- Safely migrate schema 1/2 to schema 3 with L/T defaulting to zero and existing fields/IDs unchanged.
- Add Settings manual JSON backup/restore, validation, confirmation, automatic pre-restore recovery copy and transactional replacement.
- Support older JSON backup defaults and reject corrupt/future/current-missing-counter backups.
- Extend regression tests to 33; preserve Collector styling, set catalog and application identity.


## 0.1.2+5 — Multi-TCG & vCard Early Access

Added game selection, separate vCard dashboard/history, offline manual card ownership and grouped collection gallery, four initial sets plus custom entries, gold packs and Save & Add Another. Added booster-box accounting/capacity checks, linked pulls with inherited cost, safe parent edits/deletions, schema-4 additive migration and all-game JSON backup format 3. Preserved MTG behavior and application identities. Official sources validate the classification vocabulary; no individual catalog/artwork or unverified completion statistics are bundled. Catalog-dependent views and unconfigured release/update infrastructure remain pending. 42 automated tests pass.


## 0.1.2+6 — UI Consolidation & Feature Parity

Unified MTG/vCard navigation and headers in VaultShell. Reused MTG-style booster panels, date/price fields, notes, save footer and minus/plus counters across both games. Kept all twelve vCard classifications, edition/gold/box metadata and guarded Save & Add Another. Shared statistic grids, filters, classification distribution bars and recent-opening components. Added pinned game switching and corresponding-page navigation. Preserved schema 4, backup format 3 and financial logic. All 47 tests pass; native device acceptance remains pending.
