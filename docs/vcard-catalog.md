# vCard local catalog — 0.2.2

The requested 0.2.1 milestone ships as 0.2.2 because 0.2.1 already repaired the Windows updater. This implements the specification's manual/CSV fallback. It does **not** contain a scraped, licensed, or complete official vCard card database.

## Access investigation (December 9, 2026)

Primary references:

- [Official terms](https://www.vcardtcg.com/terms-of-service): sections 2 and 5 reserve content rights and prohibit automated extraction. Express permission is needed before automated metadata access or artwork reuse.
- [Robots](https://www.vcardtcg.com/robots.txt): allows general crawling and excludes dashboard paths. This does not grant extraction, caching, or redistribution rights.
- [Official card gallery](https://www.vcardtcg.com/cards): initial response is a client-rendered Next.js loading page. No usable card dataset or JSON-LD was found in that response. No public, documented catalog API or authorized downloadable export was established.

Investigation stopped at the access restriction. No private endpoints were reverse engineered, authentication bypassed, automated card imports performed, or official artwork bundled. A client-rendered gallery does not establish permission to scrape its underlying requests. Public availability and authorized reuse are separate questions.

Rising Stars, Awakened Worlds, Divine Chaos, and Fractured Paradox are seeded as **set labels only**, with unverified coverage. Future sets can be entered by name. Printed marketing card counts are not used as completion denominators because edition/variant scope has not been verified.

### Permission request draft (not sent)

To: contact@vcardtcg.com

We are developing CardVault, an offline personal collection tracker. Could you authorize access to a versioned metadata export or documented catalog API? We need stable card/printing/creator identifiers, exact collector numbers, editions, finishes, artwork distinctions, classifications, set inclusion rules, and correction/deletion semantics. Please specify permitted request rates, local caching, attribution, and whether metadata snapshots may be redistributed through our public GitHub repository. Separately, may users cache card images/thumbnails locally, include user-provided images in private backups, and display missing cards in grayscale? We will keep automated official imports and artwork downloads disabled unless those uses are expressly permitted.

## Use in CardVault

1. Choose **vCard → Collection → Manage catalog**.
2. Choose **Add catalog variant**, or **Preview CSV / JSON**. CSV needs `name,set,collector_number,edition,finish`. Enter a catalog version and provenance reference. Do not include quantities; the existing **Import CSV** action imports ownership separately.
3. Review new/changed/unchanged counts, exact variants, warnings, and errors. Nothing is applied until **Apply catalog changes**. Any error blocks the entire import. A changed catalog revision invalidates stale previews.
4. Open a gallery card and use the existing quantity controls. Add private notes/acquisition details and optional opening associations. These are stored separately from catalog metadata and spending.
5. Attach local artwork only when you have permission to use it. Images are converted to bounded PNG thumbnails and stored in the local database for offline display and portable private backups. Official image-reference URLs are inert provenance; they are never downloaded.

The supplied [CSV fixture](vcard-catalog-example.csv) is synthetic QA data, including Alana examples. It is not an official checklist and must not be treated as complete coverage.

## Fields and identities

Optional CSV fields: `card_id,printing_id,creator,creator_id,creator_verified,creator_reference,card_type,classification,artwork,designation,alternate_art,special_edition,promo,box_topper,token,official_reference,image_reference`. Flags accept `true/false` or `1/0`. Exact collector numbers retain leading zeros and suffixes. Unknown edition/finish must explicitly say `Unspecified`, which blocks coverage verification. All classifications remain literal vCard text.

One identity is scoped to game/set and an external card ID, or an exact collector-number/name/creator fallback. A printing adds collector number, edition, artwork, designation, and optional external printing ID. A finish variant adds the exact finish. Supply stable external IDs from an authorized provider when available. Renaming identity-defining fallback fields creates a separate record rather than silently merging ownership.

Verified creator associations require a creator ID, name, and source reference. Name-only creators remain searchable but unverified. Creator entities and card associations are independent tables, ready for future creator galleries.

Exact duplicate variants are reported and ignored. Conflicting duplicate IDs reject the import. Existing identity/printing/finish associations cannot be repurposed. Existing manual card links always require explicit selection and confirmation; matching uses exact normalized set/name/number/edition/finish/creator/treatments, never fuzzy inference. Linking moves ownership lots while retaining their IDs, opening links, original purchases and notes. Ambiguous candidates are shown individually. Later purchase edits retain the confirmed catalog association.

## Snapshot updates and completion

Catalog JSON has `format: cardvault-vcard-catalog`, `format_version: 1`, a `version`, `reference`, `snapshot`, `sets`, and `cards`. Exported snapshots retain stable internal IDs, creator references and exact variants. They exclude ownership, private notes, acquisition details and local images. Export is an interchange operation, not authorization to publish proprietary content.

Catalog updates are independent of application updates: import a newer authorized CSV/JSON snapshot through the preview workflow. No automatic remote feed is configured until an authorized source and distribution rights exist. The store is local-only; no hosted API or background scraping service runs.

Incremental imports add/update metadata and checklist membership. Full snapshots replace membership for sets present in the file, retaining old metadata and all ownership. Empty/invalid imports cannot erase a catalog. Unchanged metadata is not rewritten; all changes apply transactionally. Failed imports leave the last good catalog intact and log an error. Version, provenance, synchronization time and recent results are available in the manager.

Coverage defaults to unverified and displays no inferred percentage. A full snapshot can be marked **user-reviewed** only after entering expected identity-per-edition and printing/finish counts plus a verification reference. The counts must match, editions/finishes must be resolved, and the user must compare the complete source. This is explicitly not official certification. Imported snapshot claims do not automatically grant verified status. Changed membership or metadata invalidates prior verification.

Completion uses saved membership and set-specific promo, token, topper, special-treatment, alternate-art, holo/foil and special-edition rules. Base counts one eligible identity per edition; master counts eligible printing/finish variants. Search/ownership/creator/classification/finish gallery filters do not change denominators; the edition filter intentionally scopes them.

## Storage, recovery and future provider boundary

SQLite schema 6 adds catalog sets, creators, creator links, import logs/revision state, personal card details and local images. Prior tables and all prior rows are preserved during migration, with a pre-migration recovery snapshot. Catalog writes never create booster or purchase records, alter prices, or infer physical cards from aggregate pulls. Ownership uses the existing shared collection tables and game keys; MTG and vCard remain separate.

Backup format 5 includes the new tables and private local images. Older backup formats remain readable; missing new tables are safely initialized. Restore validates relationships and image hashes before transactional replacement and writes a recovery backup. Keep pre-migration recovery data if rolling back; schema 5 binaries cannot open schema 6 databases.

Future authorized adapters should emit `CatalogInput` into `VcardCatalogStore.preview/apply`, never write ownership or purchase tables. Search, set listing, creators, variant resolution and gallery are local and provider-independent. Suggested future read-only API mappings are `/games/vcard/sets`, `/cards?set=&q=`, `/printings/:id`, `/creators/:id/cards`; no such HTTP service is implemented. Ownership remains a private local concern.
