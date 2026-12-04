# CardVault V0.1.2 — Multi-TCG & vCard Early Access

**Development priority: HIGH**

## Objective

Introduce vCard as CardVault's second supported TCG while preserving all existing Magic: The Gathering functionality.

This update should make CardVault usable for tracking actual vCard booster openings, individual cards, variants, and purchases.

**Do not wait for MTG's full Scryfall database integration before implementing vCard.**

## 1. Multi-TCG architecture

Refactor the existing application to support multiple trading card games through a shared collection-management framework.

Initially supported:
- Magic: The Gathering
- vCard

Requirements:
- Add a TCG selector to the application.
- Maintain separate dashboards, collections, and statistics for each game.
- Share reusable logging, history, spending, storage, and navigation components.
- Support game-specific rarities, card types, editions, and finishes.
- Preserve all existing MTG records.
- Design the architecture to accommodate additional TCGs later.

Maintain The Collector visual theme throughout.

## 2. vCard booster tracking

Implement the existing Add Booster workflow for vCard.

Supported sets initially:
- Rising Stars
- Awakened Worlds
- Divine Chaos
- Fractured Paradox

Support future sets without requiring database restructuring.

Fields:
- Set
- Edition (where applicable)
- Booster type
- Opening date
- Optional purchase price
- Gold pack indicator
- Notes
- Rarity/classification breakdown

Use vCard-specific classifications rather than MTG rarity categories. Validate them against the actual card catalog.

Support one-pack-at-a-time logging with a Save & Add Another function.

## 3. Booster box tracking

Allow users to register an entire booster box as a purchase.

Fields:
- TCG
- Set
- Edition
- Number of packs
- Total purchase price
- Purchase date
- Optional notes

Individual booster openings can be associated with the purchased box.

Requirements:
- Automatically calculate effective cost per pack.
- Prevent double-counting spending when logging packs from a purchased box.
- Track opened and remaining packs.
- Support separately purchased packs.
- Support promotional box toppers as separate items.

This system should eventually be available for MTG as well.

## 4. Individual card logging

Unlike the initial MTG booster tracker, vCard should support individual card entries immediately.

Provide:
- Card name
- Creator/VTuber
- Set
- Collector number
- Classification/rarity
- Edition
- Finish (regular, holographic, etc.)
- Alternate artwork or special variant
- Quantity owned
- Optional association with a booster opening

Allow searching and selecting cataloged cards when a valid catalog is available.

Until then, support manual card entry so tracking is not blocked.

Do not invent missing card metadata or unsupported variants.

## 5. Collection gallery

Create the initial vCard collection gallery.

Features:
- Grid-based card browsing
- Card artwork when available
- Owned-card highlighting
- Missing cards displayed in grayscale
- Filters for set, rarity, edition, finish, and ownership
- Duplicate quantity tracking
- Card detail view
- Alternate versions grouped under their corresponding card

The gallery should use The Collector's charcoal and antique-gold styling.

## 6. Set completion tracking

Implement the foundation for:
- Base set completion
- Variant/master set completion
- Missing-card lists
- Unique card ownership

Calculate completion percentages only when a sufficiently complete and verified set checklist is available.

If the catalog is incomplete, label completion statistics unavailable rather than displaying misleading percentages.

## 7. vCard card catalog

Investigate an authorized source for vCard card metadata and artwork.

Requirements:
- Support local caching and offline browsing.
- Preserve stable identifiers for individual cards and variants.
- Allow manual entries without requiring an online catalog.
- Do not assume an official public API exists.
- Avoid scraping or redistributing protected artwork without appropriate permissions.
- Make the catalog replaceable or expandable without losing ownership records.

## 8. Dashboard and history

Reuse the existing CardVault dashboard and history systems.

vCard dashboard:
- Packs opened
- Booster boxes purchased
- Money spent
- Cards collected
- Rarity breakdown
- Recent openings
- Set filters

History:
- Individual booster entries
- Associated card pulls
- Purchase prices
- Editing and deletion
- Search, filters, and sorting

All statistics must be calculated from actual saved records.

## 9. Data integrity and updates

- Preserve existing MTG collection data.
- Introduce safe database migrations.
- Maintain Windows compatibility.
- Maintain Android compatibility.
- Preserve local-first storage.
- Support backup and restore.
- Retain GitHub release/update infrastructure.
- Do not overwrite existing user data during upgrades.

## 10. Scope boundaries

Prioritize working vCard tracking over extensive visual polish.

Defer if necessary:
- Card market valuations
- Creator-specific collection achievements
- Deck building
- Advanced analytics
- Cloud synchronization
- Elaborate animations

These remain planned for subsequent updates.

## Acceptance criteria

V0.1.2 is successful when:

1. Users can switch between MTG and vCard.
2. Existing MTG booster tracking works unchanged.
3. Users can log vCard booster openings.
4. Users can register and track booster boxes.
5. Users can manually record individual vCard cards and variants.
6. Ownership and duplicates persist after restart.
7. Spending calculations avoid double-counting box purchases.
8. Users can browse their saved vCard collection.
9. Available catalog data is clearly distinguished from manually entered information.
10. Windows and Android builds work without data loss.

**Primary goal: Deliver an actually usable vCard tracker as soon as possible, prioritizing Divine Chaos and Fractured Paradox collectors.**

Implement core functionality first. Do not delay the release solely for a complete official card catalog or elaborate gallery artwork.