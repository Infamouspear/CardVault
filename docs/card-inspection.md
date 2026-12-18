# Card inspection and physical variants

In vCard Collection, choose **Search cards / Add from catalog**. Search an imported card, open its inspection window, select an edition and finish, adjust quantity, and save. When physical availability is unknown, **Record observed edition / finish** records only a version you personally observed. Its availability remains unverified. Existing manual records remain separate unless explicitly identified; aggregate booster counts never create individual cards.

The Windows viewer has artwork and edition controls on the left, with name, classification/PL, element, set, finishes, ownership, description, illustrator and actions on the right. Android stacks these in the same order. Primary actions remain accessible while information scrolls. Previous/next arrows and Windows keyboard arrows navigate the filtered gallery. Changes remain drafts until saved; closing asks before discarding unsaved quantities.

Owned variants have a gold background. Selection uses an outline. Selecting a missing variant does not create ownership. Every edition/finish combination has its own quantity. Stable identifiers prevent adding the same source version twice. All changed quantities save in one transaction. Existing prices, opening associations and private notes are retained.

## Local artwork

Choose **Cache local artwork** and select the permitted local TTS `Mods/Images` directory. The importer matches source URL identifiers to local filenames, resolves inherited deck mappings, crops the exact grid cell, preserves aspect ratio, and creates bounded JPEG thumbnails. It never contacts Steam or the official card website. The cache is capped at 96 MB and included in private backups. Android can use restored artwork from a Windows-created backup. Actual native Android installation was not part of this verification cycle; responsive layouts and the release APK are checked separately.

The supplied local source has 1,264 identities and all 1,264 thumbnails were cached successfully. Seven conflicting set associations are displayed separately by set to avoid merging physical ownership. Actual Abyssal Guumi, Shylily and SmugAlana artwork associations were checked through local acceptance tests. Artwork files and the derived user catalog stay outside Git and public releases.

## Authorized metadata

The [official terms](https://www.vcardtcg.com/terms-of-service) still prohibit automated extraction. No documented public metadata API or authorized complete export was established. There is no website scraper. Elements, printed effects, illustrator credits, collector numbers and physical finish availability stay unknown unless verified manually or imported from an authorized source. Simulator imagery never verifies holographic availability.

Use **Card details / source verification** to enter individual details and a reference. **Import authorized card details** accepts JSON with `format: cardvault-vcard-details`, `version: 1`, and a `records` array. Each record uses the catalog scope ID shown under **Source and verification** and includes `reference`, `verified`, `availability_complete`, optional `element`, `description`, `artist`, `collector_number`, `power_level`, `official_url`, `editions`, and `physical_variants`. Each physical variant has `edition`, `finish`, `verified`, and an optional reference. Verified claims need references. Unverified imports cannot overwrite verified detail records. Imports validate all records before a transaction.

Edition availability can be known while its finishes remain unknown. Do not infer a complete cross-product. Complete variant coverage is displayed only when its available variants have been explicitly verified. Unknown or additional unverified variants keep results provisional. vCard base completion counts a unique identity once across editions; master completion counts distinct eligible physical variants in the verified saved checklist. Existing MTG completion semantics remain unchanged.

## Preservation and verification

Schema 7 adds `card_inspection_metadata` and `card_artwork_cache`; existing rows are not rewritten. Backup format 6 includes these records and remains compatible with older backups. Pre-migration SQLite recovery snapshots remain enabled. Artwork hashes, payload sizes and dimensions are checked on restore.

Tests cover independent quantities, stable identifiers across both entry paths, set/PL/artwork separation, atomic rollback, verified-metadata protection, backup/restore, crop-cell accuracy, desktop/mobile layout, observed variants, and keyboard/touch navigation. A schema-6 copy of the user's actual vault migrated to schema 7 with every existing row unchanged. The live vault was not migrated or reset during development.

Desktop and Android-width screenshots use private local artwork; they are not bundled in this repository. Abyssal Guumi's visible metadata was manually verified from the user-supplied reference screenshot. Only its shown First Edition finishes were recorded as verified; full availability remains provisional. Other cards' missing official metadata remains clearly labeled instead of inferred.
