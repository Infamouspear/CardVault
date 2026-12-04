# CardVault — vCard UI Consolidation & Feature Parity Patch

**Priority:** High  
**Target:** Next available patch  
**Platforms:** Windows and Android  
**Design:** The Collector — Charcoal, Antique Gold, Ivory

## 1. Objective

Unify the Magic: The Gathering and vCard interfaces so they feel like two sections of the same application rather than separate applications.

**Use the existing MTG interface as the primary visual and interaction reference.**

The current vCard implementation has a different layout, manually entered card counts, inconsistent dashboard styling, and different navigation patterns.

Correct these inconsistencies while preserving all existing functionality and saved records.

## 2. Shared Add Booster Interface

Refactor MTG and vCard booster logging to use the same reusable Flutter components.

### Desktop layout

Match the existing MTG two-column design:

- **Left panel:** Booster Details
- **Right panel:** The Pulls
- **Bottom panel:** Collector's Notes
- **Footer:** Save and Save & Add Another

Maintain consistent panel widths, typography, padding, borders, colors, and buttons.

On Android, stack these panels vertically while retaining the same styling.

### vCard-specific fields

Preserve:
- Set selection, including custom sets
- Edition
- Booster type
- Opening date
- Optional purchase box association
- Gold pack indicator
- Optional purchase price
- Collector's Notes

These fields should use the same styled inputs, selectors, and date controls as MTG wherever appropriate.

The game selector must remain visible and accessible.

## 3. Replace Manual Counts With +/- Counters

**This is a primary requirement.**

The current vCard implementation uses manual numeric input fields. Replace these with the existing MTG-style counter controls.

Each classification must display:

**Classification Name    [−] [Count] [+]**

Requirements:
- Reuse the MTG counter component.
- Default counts to zero.
- Prevent negative values.
- Allow quick repeated adjustments.
- Maintain consistent button sizes and spacing.
- Preserve counts while navigating between fields.
- Maintain keyboard and touchscreen compatibility.
- Ensure counters work reliably without requiring manual number entry.

### Preserve vCard classifications

Retain all currently supported classifications:

- Uncommon
- Rare
- Ultra Rare
- God Rare
- Secret Rare
- Mascot
- Support
- World
- Promo
- Box Topper
- Paradox
- Unclassified

Do not force vCard into MTG's rarity system.

Do not silently remove or merge existing classifications.

## 4. Save & Add Another Behavior

Maintain both actions:

**Save**
- Validate the entry.
- Save it to the local database.
- Show confirmation.
- Return to the appropriate collection view or History.

**Save & Add Another**
- Save the current entry.
- Retain the selected TCG, set, edition, booster type, purchase box, and price.
- Reset all pull counters to zero.
- Reset the gold pack indicator.
- Clear the notes unless explicitly configured otherwise.
- Remain on Add Booster, ready for the next pack.

Do not allow duplicate submissions from repeated button presses.

## 5. Unified Dashboard Architecture

The current MTG Dashboard is the approved reference implementation.

Refactor the dashboards to share the same:
- Header
- TCG selector
- Add Booster button
- Statistic card components
- Filters
- Distribution charts
- Recent Openings layout
- Navigation
- Typography
- Spacing and visual styling

Switching between MTG and vCard should change the game-specific data and available statistics, not the entire user experience.

Avoid maintaining independent dashboard designs that will diverge over time.

## 6. Dashboard Header and Navigation

Both dashboards should use:

- "Your Personal Vault" branding
- Consistent Dashboard heading
- Visible TCG selector
- Prominent gold Add Booster action
- Set filter
- Date filter

Retain any useful search and sorting functionality already present in the vCard dashboard.

Use the existing Windows sidebar and mobile navigation patterns.

Do not introduce unnecessary additional navigation layers.

## 7. Shared Statistic Cards

Use the same existing MTG-style statistic cards with:
- Charcoal surfaces
- Subtle borders
- Antique-gold icons
- Large ivory numerical values
- Muted explanatory text
- Consistent dimensions and spacing

### MTG statistics

Preserve:
- Packs opened
- Total spent
- Mythics pulled
- Foils pulled
- Basic Lands
- Tokens / Other

### vCard statistics

Include:
- Packs opened
- Boxes purchased
- Known spending
- Cards recorded in openings
- Individually owned cards
- Unique cards / versions
- Duplicate copies

Use a responsive grid that fills the available width logically.

Avoid leaving isolated statistic cards surrounded by unnecessary blank space.

## 8. vCard Classification Distribution

Replace the current text-only classification breakdown with the same horizontal bar presentation used on the MTG dashboard.

Requirements:
- One labeled bar per classification.
- Show count and percentage.
- Use distinct, consistent colors.
- Hide zero-count classifications optionally, with a way to reveal all.
- Calculate percentages from actual recorded opening totals.
- Update automatically when filters change.

Preserve all vCard classifications.

Do not combine individually owned card records with booster-pull counts, as doing so could double-count the same physical cards.

The chart should use the same visual components as MTG, configured for vCard's classification system.

## 9. Unified Recent Openings

Use the same Recent Openings component for both TCGs.

Each entry should display:
- Set name
- Opening date
- Booster type
- Important rarity/classification counts
- Price, when known
- Gold pack status, where applicable

Selecting an entry should open its details.

Maintain View, Edit, and Delete functionality.

Use the same spacing, icons, typography, hover states, and selection feedback.

## 10. Purchase and Spending Integrity

Preserve the current vCard purchase-box system.

Requirements:
- Box purchases are recorded separately from booster openings.
- Box-linked boosters must not double-count purchase spending.
- Effective price per pack can be calculated from the box purchase.
- Independently purchased packs retain their individual purchase prices.
- Unknown prices must remain distinct from zero-dollar purchases.
- Existing box associations must survive editing and updates.

Any dashboard refactoring must preserve these financial calculations.

## 11. Shared Flutter Architecture

Prefer reusable components rather than separate MTG/vCard implementations.

Recommended shared components:
- TCG selector
- Dashboard header
- Statistic cards
- Rarity/classification counters
- Distribution bars
- Set selectors
- Date picker
- Price input
- Notes panel
- Recent Openings list
- Save controls
- Dialogs and notifications
- Empty and loading states

Game-specific configuration should determine:
- Available classifications
- Required metadata
- Booster types
- Optional fields
- Relevant statistics
- Terminology

Do not unnecessarily rewrite functioning MTG business logic.

## 12. Collector Visual Design

Maintain the approved palette:

| Element | Color |
|---|---|
| Background | `#101214` |
| Sidebar | `#17191B` |
| Panels | `#202326` |
| Antique Gold | `#C9A66B` |
| Highlight Gold | `#E0C38B` |
| Primary Text | `#F2EEE5` |
| Secondary Text | `#A5A6A8` |
| Borders | `#393735` |

Maintain the existing CardVault branding and Monogram Vault identity.

Favor visual consistency and usability over unnecessary decorative elements.

## 13. Data Preservation

**No existing collection records may be lost.**

Requirements:
- Preserve all MTG entries.
- Preserve all vCard entries.
- Preserve booster-box purchases.
- Preserve individually cataloged cards.
- Maintain stable database identifiers.
- Apply safe database migrations if needed.
- Preserve backup and restore compatibility.
- Maintain existing GitHub updating functionality.

Do not reset the database or create incompatible parallel storage systems.

## 14. Testing and Acceptance Criteria

The patch is complete when:

- [ ] MTG Add Booster remains fully functional.
- [ ] vCard Add Booster matches MTG's approved layout.
- [ ] All vCard classifications have functional +/- counters.
- [ ] Save & Add Another retains the correct metadata and resets pull counts.
- [ ] Both dashboards share the same visual structure.
- [ ] Both dashboards use consistent statistic cards.
- [ ] vCard classification counts display as colored distribution bars.
- [ ] Recent Openings use a unified component.
- [ ] Game switching works without navigation inconsistencies.
- [ ] Editing and deleting records recalculate statistics correctly.
- [ ] Box-linked purchases are not double-counted.
- [ ] Previously saved records remain intact.
- [ ] Windows layouts are responsive.
- [ ] Android layouts are responsive.
- [ ] No regressions occur in existing MTG functionality.

## 15. Scope Restrictions

Do not expand this patch into unrelated features.

Defer:
- Full vCard catalog synchronization
- Complete collection galleries
- Advanced set completion
- Market valuation
- Deck building
- Cloud synchronization
- Elaborate animations

Those remain on the future roadmap.

**Final instruction:** Make vCard feel like a native part of CardVault. It should share MTG's interface quality, layout consistency, and interaction design while retaining the classification rules and collection functionality unique to vCard.