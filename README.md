# CardVault — MTG & vCard Collector

CardVault 0.2.4 is an offline Flutter booster and individual-card tracker for Windows and Android, using The Collector theme. Booster totals, card ownership and purchase spending are independent.

**Card inspection:** Choose **vCard → Collection → Search cards / Add from catalog**, then **Cache local artwork** to import permitted TTS sheets. Open a card, select a verified or observed physical edition/finish, adjust quantity and save. See [inspection and metadata guide](docs/card-inspection.md). Schema 7 and backup format 6 add cached artwork and source-verified details while preserving existing records.

vCard box and booster forms offer **First Edition** and **Limited Edition** choices. The purchased-box selector filters by set and selected edition, shows readable details and remaining packs, and copies the box's saved edition when selected. Leave the edition unspecified to browse all boxes in that set.

**New:** [Local Tabletop Simulator catalog importer](docs/vcard-tts-import.md), plus [manual/CSV vCard catalog management](docs/vcard-catalog.md). In **vCard → Collection**, choose **Simulator catalog** to import your local Workshop JSON. The application bundles neither the source catalog nor its artwork. Simulator identities remain separate from physical editions, finishes, ownership and completion.

## Install and open

Download the Windows installer or signed Android APK from [Infamouspear/CardVault Releases](https://github.com/Infamouspear/CardVault/releases). Existing users can use **Settings → Updates → Check for Updates**. Windows runs independently; Flutter and an Android emulator are not required to use the installed app.

The Windows application identity and database path are unchanged: `%APPDATA%/com.cardvault/CardVault/cardvault.sqlite`. Application files are installed separately under `%LOCALAPPDATA%/Programs/CardVault`, or the existing install directory during an update. Android retains its application ID and compatible release signing certificate. Do not uninstall the previous application to update it.

## Collection

Choose **MTG** or **vCard**, then **Collection**. Both use the same gallery and quantity controls.

- **MTG:** choose **Add Card • Scryfall search**, enter a card name or a set code plus exact collector number, select a printing, choose its finish and save the quantity. Cached alternate printings can be selected in card details. Double-faced cards have a face selector.
- **vCard:** choose **Add manual card** or **Import CSV**. Enter the printed collector number, creator, edition, finish and treatment when known. Rising Stars, Awakened Worlds, Divine Chaos, Fractured Paradox and custom/future sets are supported through manual set entry. Unknown details remain unspecified.
- Open any card to use **+ / −**, enter an exact quantity, or remove ownership. Removing ownership keeps catalog metadata. An optional opening association applies to newly added copies, without changing aggregate pulls or spending.
- Search cached cards and use set, edition, Owned, Missing and Duplicate filters. **Base Set** groups identities within each edition; **All Variants** shows individual printing/finish variants. Cards sort naturally by collector number, with 36 entries per page.
- **Refresh set checklist** downloads a complete English Scryfall set snapshot. Missing cards can only appear after their metadata has been cached. Previously cached metadata and images remain usable offline.

### Completion and imagery

Completion is shown only for a verified complete checklist snapshot. The denominator is the saved checklist, independent of gallery text/ownership filters. The edition filter intentionally scopes completion to that edition. Base completion counts one eligible identity per edition, owned in any eligible printing/finish. Master completion counts eligible printing/finish variants owned at least once. Promo, token/insert, box-topper and special-treatment inclusion rules are saved separately for each set. Deleted catalog variants are excluded from a refreshed denominator but their ownership is retained.

MTG checklist scope is explicitly English Scryfall printings with paper eligibility; it is not a claim to cover every language or historical product configuration. vCard catalogs default to **unverified**. Full physical catalogs require explicit user coverage review and a source reference before percentages appear; changes invalidate that review. Simulator records alone never produce physical set completion.

[Scryfall's image guidelines](https://scryfall.com/docs/api) prohibit desaturating artwork. Missing MTG cards therefore use a gray frame and **Missing** label while retaining original full-card artwork. No copyright/artist text is obscured, no images are distorted, and double-faced images remain separate. Artist attribution and the exact Scryfall printing link are available in details. Card imagery © Wizards of the Coast and its credited artists.

MTG images are downloaded on demand into the local `card-images` cache, bounded to 256 MB. They are not included in releases or backups. vCard official/simulator image URLs are not downloaded. Explicitly attached local vCard thumbnails are stored in the vault and included in private backups. Artwork is never bundled in application releases. Unavailable images show a placeholder.

## CSV import

See [docs/collection-csv-example.csv](docs/collection-csv-example.csv). Required headers are `name,set,quantity`. Optional headers: `game,collector_number,edition,finish,creator,rarity,treatment,identity_key,opening_id,external_id`.

Use a stable, unique `external_id` for each ownership row. Reimporting that ID replaces its quantity, rather than adding copies. Without an external ID, the row's metadata and occurrence index form its stable identity; changing that metadata can create a new row. Imports are atomic: invalid quantities, malformed rows or invalid opening links reject the whole import. Quoted commas, quotes, multiline values and UTF-8 are supported. Limit: 10 MB / 10,000 rows.

Use the same `identity_key` to explicitly group alternate manual printings within a set. Editions and finishes stay separate. This is manual metadata, not an assertion that any official checklist is complete. CSV imports do not create purchases or booster entries.

## Data preservation and backups

Schema **6** extends the normalized collection with local catalog provenance, creator associations, private details, local artwork and separate simulator identities. Upgrade saves an independently readable SQLite recovery snapshot before migration. Existing MTG booster rows and vCard purchase/box/opening/card rows remain unchanged, including prices and links. Existing explicit card quantities remain manual ownership lots; old aggregate booster rarity counts never become individual physical cards.

Catalog refreshes upsert stable identifiers and never delete owned records. A printing's identity/game/set or a variant's printing/finish cannot silently change. Existing vCard purchase records continue to account for spending; the collection holds current quantities independently. Editing a legacy purchase price does not resurrect copies removed through the gallery.

**Settings → Backup and restore** exports JSON format **5** with all games, booster entries, purchases, associations, card metadata, exact variants, ownership lots, set rules/checklists, local catalog provenance, simulator identities, private notes and attached vCard thumbnails. Restore validates the complete graph before replacing data, saves a recovery backup first and uses one transaction. Supported older backups import explicit card records as manual ownership. Restoring an older backup replaces the current vault with what that backup contains.

Limits: 200 MB JSON; 100,000 MTG openings; 100,000 multi-TCG records; 20,000 set metadata records; 300,000 rows per collection table. Raw SQLite import is not exposed in the app. Earlier binaries cannot open a schema-6 vault; retain the pre-migration recovery snapshot when rolling back.

## Updates and release builds

The existing GitHub updater remains configured exclusively for **Infamouspear/CardVault**. Manual/automatic checks, release notes, verified SHA-256 downloads, cancellation and Windows rollback are preserved. Windows uses a stable per-user Inno Setup identity with app-local C++ runtime DLLs. The updater waits for the previous process, installs separately and verifies the relaunched app acknowledges opening its vault. Android delegates APK installation to Android with user confirmation; security prompts are never bypassed.

GitHub Actions builds both platforms, runs analysis and tests on Windows, checks Android application ID/version/signing, and publishes only after both builds succeed. Signing keys and local databases are excluded from Git. Windows binaries are not Authenticode-signed; Android release signing remains compatible with prior published APKs.

## Provider research

- [Scryfall API and image guidelines](https://scryfall.com/docs/api), [image formats](https://scryfall.com/docs/api/images), and [rate-limit guidance](https://scryfall.com/docs/faqs/i-m-having-trouble-accessing-the-scryfall-api-or-i-m-blocked-17). Requests identify CardVault and use HTTPS/JSON, serialized with at least 150 ms between calls. Rate limits and partial downloads stop without replacing the last good checklist.
- [vCard official set catalog](https://www.vcardtcg.com/cards) and [creator listings](https://www.vcardtcg.com/stars). Public browsing does not establish a documented public API or permission for automated full catalog/artwork import. No site internals were reverse-engineered or scraped; the replaceable manual provider is intentional.

See [VALIDATION.md](VALIDATION.md) for current validation and historical milestone records. No market valuation, deck building, cloud synchronization or elaborate animation is implemented.
