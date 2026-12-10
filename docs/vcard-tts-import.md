# Local Tabletop Simulator catalog prototype

Canonical application repository: `Infamouspear/CardVault`. This prototype is included in 0.2.2 (0.2.1 already contains the updater repair).

## Local source findings

The user supplied Workshop file `3453295840.json`, whose title is `Official VCard TCG`, save version `v14.2.2`, and source save date September 25, 2026. [The Workshop listing](https://steamcommunity.com/sharedfiles/filedetails/?id=3453295840) identifies VCardTCG as its creator. This establishes source context, not a license to redistribute its assets. No express redistribution grant was found in the listing; website content restrictions are documented in [catalog access research](vcard-catalog.md). Imported artwork and catalog data are intentionally excluded from the repository and release assets. No Steam image URLs are fetched by the importer.

Local inspection found:

- 2,916 gameplay card instances, deduplicated into 1,264 simulator CardIDs.
- Seven CardIDs contain conflicting set suffixes. These are retained as source conflicts rather than resolved by guesswork.
- All instances resolve to in-bounds image-sheet cells using their contextual parent deck definitions.
- Smugalana has seven distinct simulator identities across PL levels and set/variant markers. They remain separate. These do not prove seven physical finish variants.

The full source JSON and derived SQLite prototype remain private in the user's workspace. Public tests use small synthetic fixtures; the optional real-file acceptance test reads an explicitly supplied local path.

## Import and browse

Choose **vCard → Collection → Simulator catalog → Import local TTS JSON**. Select the local Workshop file, review the instance/identity counts and conflict warnings, then apply. Search names, raw CardIDs, PLs and classifications; filter set claims, classification or PL; open a tile for source references and grid coordinates. Windows and Android use the same offline browser.

The app stores source IDs, all nickname aliases, raw classification tags, PL values, set claims, source object paths/GUIDs, sheet mapping references and provenance (Workshop ID, file SHA-256, source version/date, import date). The input parser never executes Lua/XML/scripts. Nested decks, bags and alternate states are traversed with depth/object/file-size limits. Reimporting the same source upserts the same namespaced IDs; removed records are retained rather than deleting potentially useful history. Imports are transactional.

“Verified against local source” means the parsed name agrees across occurrences of that CardID in the imported file. It does **not** authenticate physical printings, creator identities, image crops or catalog completeness. Set names are unverified interpretations of nickname `S2`/`S3`/`S4` markers (and an unprefixed set-1 convention); unknown markers remain unknown. Raw source labels and conflicting claims are always retained.

Simulator IDs do not populate physical collector numbers. Physical edition, finish, creator ID and collector number stay null/unverified. `P`/`FA` suffixes are preserved literally rather than interpreted as a physical foil, promotional edition or special classification. Tags remain literal source classifications. No ownership is inferred from repeated gameplay copies and no master-set denominator is created. To record a physical copy, use the normal manual card/catalog workflow with metadata established from that physical card.

## Image-sheet investigation

[The TTS save format](https://kb.tabletopsimulator.com/custom-content/save-file-format/) associates CardIDs with custom deck definitions. [Custom deck documentation](https://kb.tabletopsimulator.com/custom-content/custom-deck/) describes sheet grids and hidden-card cells. The prototype derives `sheetId = CardID ~/ 100`, `index = CardID % 100`, `column = index % NumWidth`, `row = index ~/ NumWidth`. Coordinates are zero-based and top-to-bottom. A future crop rectangle for a W×H pixel sheet is `(column*W/NumWidth, row*H/NumHeight, W/NumWidth, H/NumHeight)`; pixel rounding needs review at shared boundaries.

Resolve the matching CustomDeck key from the card's local definition or nearest containing deck. Many source card objects contain an unrelated local key; using the first available sheet would produce incorrect artwork. The parser carries parent definitions and selects only the exact CardID prefix. It does not guess from the first sheet or fetch a URL when unresolved. Out-of-range/missing grids stay unresolved with warnings. Multiple mappings for one ID remain visible for review.

Stored cells have not been visually verified against printed cards. No individual images are cropped or downloaded automatically. The gallery uses placeholders until image usage, local caching, transformation and redistribution rights are established. Local physical-card image attachment remains an explicit user action in the normal collection gallery.

## Preservation and tests

Schema 6 adds separate `vcard_simulator_cards` and `vcard_simulator_imports` tables. Simulator records do not enter physical printing/finish/ownership/checklist tables. Backup format 5 includes these private metadata tables; restore validates identifiers, provenance and sheet coordinates before any replacement. Existing MTG/vCard histories, prices, box associations, ownership, notes and updater code are preserved.

Synthetic tests cover inherited-sheet resolution, exact cell coordinates, duplicate gameplay copies, conflicting set claims, unknown finishes, malformed grids, idempotent imports, backup/restore, and preservation of existing physical ownership/purchases. An opt-in real-file test verifies counts, Smugalana separation, SQLite persistence after reopening and backup validation. Existing-row migration is tested against synthetic schema-5 data and an isolated copy of the user's vault.

No imported source catalog, sheet collection, private SQLite file or user data is part of the distributable application. Import the local source after installing; the application does not bundle it.
