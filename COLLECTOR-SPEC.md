# CardVault V0.1.1 — The Collector Visual Design Specification

## 1. Objective

Implement the approved **The Collector** visual identity across CardVault V0.1.1 while delivering the previously planned Core Tracker functionality.

CardVault should resemble a premium digital trading-card collection vault rather than a generic desktop utility or default Flutter application.

The visual design should feel elegant, cohesive, collectible, and professional.

**Important:** Do not sacrifice functionality, responsiveness, or readability for decoration. Preserve the existing Flutter project, database architecture, and working navigation.

## 2. Approved visual direction

**Theme:** The Collector  
**Logo:** Concept 2 — Monogram Vault  
**Overall aesthetic:** Premium charcoal and antique gold  
**Design philosophy:** Clean functionality with restrained luxury styling

Design characteristics:
- Layered charcoal backgrounds instead of pure black
- Warm antique-gold highlights and active states
- Dark panels with subtle outlines
- Elegant typography for titles and branding
- Highly readable typography for everyday controls
- Card-inspired shapes and restrained decorative framing
- Consistent layouts across Windows and Android

Avoid excessive gradients, heavy glow effects, ornate fantasy borders, large animations, or visual clutter.

## 3. Official color palette

### Core interface colors

| Purpose | Hex |
|---|---|
| Main background | `#101214` |
| Sidebar background | `#17191B` |
| Panel/card surface | `#202326` |
| Primary antique gold | `#C9A66B` |
| Secondary/hover gold | `#E0C38B` |
| Primary text | `#F2EEE5` |
| Secondary text | `#A5A6A8` |
| Panel borders | `#393735` |

### Rarity colors

| Rarity | Hex |
|---|---|
| Common | `#84909B` |
| Uncommon | `#AEB9C4` |
| Rare | `#D5B65C` |
| Mythic Rare | `#C87542` |
| Foil | `#9B8BD0` |

### Status colors

| Status | Hex |
|---|---|
| Success | `#68B596` |
| Warning | `#E0AC58` |
| Error | `#D87575` |

Centralize all colors as reusable Flutter theme tokens. Avoid scattered hardcoded values throughout the interface.

Provide accessible contrast and clearly distinguish interactive controls from decorative elements.

## 4. Logo and application identity

Use the supplied **Concept 2 — Monogram Vault** reference image as the approved visual direction.

The logo features:
- A stylized interlocking CV monogram
- A rectangular card-inspired frame
- Refined geometric ornamentation
- Antique-gold metallic appearance
- A dark charcoal backdrop
- An elegant CardVault wordmark

Create a consistent branding system with:

1. **Application icon:** Square format with a dark background and a simplified CV emblem.
2. **Sidebar/header logo:** Compact emblem alongside the CardVault wordmark.
3. **Full branding:** Larger emblem and wordmark for About, README, and release materials.
4. **Windows assets:** Properly sized desktop, taskbar, executable, and installer icons.
5. **Android assets:** Adaptive launcher icon with appropriate safe-area padding.

Use the supplied reference as inspiration, not as an excuse to generate an unrelated logo.

If exact reconstruction requires artwork or source assets unavailable to the development environment, document the limitation. Do not silently substitute an unrelated icon.

Prefer vector-based assets where practical. Ensure legibility at small icon sizes. Avoid embedding copyright-protected MTG logos or official Magic symbols in the app branding.

## 5. Typography

Use two complementary typography roles.

**Display typography**
- Elegant serif or refined serif-inspired typeface
- Used sparingly for CardVault branding and major page titles
- Must remain readable at typical Windows display scales

**Interface typography**
- Clean sans-serif typeface
- Used for forms, statistics, navigation, tables, and descriptions
- Excellent readability on Windows and Android

Use consistent heading hierarchy, weights, and spacing.

Avoid using decorative serif typography throughout the entire interface.

## 6. Windows navigation

Implement a permanent left sidebar.

Navigation:
- Dashboard
- Add Booster
- History
- Settings

Styling:
- Charcoal sidebar background
- CardVault emblem and wordmark at the top
- Muted navigation icons and text
- Antique-gold active navigation indicator
- Subtle hover and pressed states
- Consistent icon sizes and alignment

Do not include nonfunctional future navigation such as Sets or Deck Builder until those features exist.

The sidebar should not dominate the content area.

## 7. Mobile navigation

Use a bottom navigation bar with:
- Dashboard
- Add Booster
- History
- Settings

Retain the same color palette and component styles as Windows.

Adapt form layouts and dashboards for narrow screens, including scrolling where necessary.

Do not simply shrink the Windows interface.

Ensure buttons, counters, and navigation targets are comfortable for touch interaction.

## 8. Dashboard

Implement the approved overall collection dashboard with set and date filters.

Primary statistics:
- Packs opened
- Total spent
- Mythics pulled
- Foils pulled

Additional sections:
- Rarity distribution
- Recent openings
- Prominent Add Booster action

Visual requirements:
- Dark statistic cards with subtle borders
- Gold-accented icons
- Warm ivory numerical values
- Muted secondary labels
- Rarity-specific visualization colors
- Consistent spacing and panel sizing

Windows may use multiple columns; mobile should reflow to a narrower layout.

All statistics must come from real persisted data. Do not populate the shipped dashboard with fictional entries.

Provide a polished empty state when no boosters have been logged.

## 9. Add Booster screen

Use the approved one-booster-at-a-time workflow.

Desktop layout:
- Booster details on the left
- Rarity and foil counters on the right
- Notes and save controls clearly accessible

Mobile layout:
- Vertically stacked sections
- Large, comfortable counter buttons
- Save action easily accessible without horizontal scrolling

Form styling:
- Charcoal input fields
- Subtle gold focus indicators
- Clearly labeled dropdowns
- Rarity-specific colored indicators
- Gold primary Save Booster button
- Muted secondary Reset/Clear button

Preserve all functional V0.1.1 requirements, including optional price, opening date, notes, foil counts, and persistent storage.

Do not introduce individual card lookup or Scryfall integration in this version.

## 10. History screen

Use a polished dark table on Windows and a compact card/list layout on Android.

Display:
- Opening date
- MTG set
- Booster type
- Purchase price, if known
- Rarity counts
- Foil totals
- Notes where appropriate

Include:
- Search
- Filters
- Sorting
- View details
- Edit
- Delete with confirmation

Use subtle row separators and hover highlights.

Use gold to indicate active selection or focus, not to color every row.

Maintain a clear distinction between unknown and zero-dollar purchase prices.

## 11. Shared components

Create reusable styled Flutter components for:
- Primary and secondary buttons
- Text inputs
- Dropdowns
- Numeric counters
- Statistic cards
- Navigation items
- Search/filter controls
- Dialogs
- Notifications
- Empty states
- Loading states

Use consistent spacing, approximately 8–12 px corner radii where appropriate, and restrained shadows.

Support keyboard navigation, visible focus indicators, and standard desktop interactions.

## 12. Performance and responsiveness

The design must remain lightweight and responsive.

Avoid unnecessary animation loops, oversized image assets, excessive blur, or resource-heavy effects.

Test:
- Windows at common display resolutions and scaling settings
- Resizable desktop windows
- Narrow Android screen widths
- Long MTG set names
- Large collection statistics
- Empty states
- Long History lists

The interface must remain usable without clipping or overflow.

## 13. Scope restrictions

V0.1.1 must not introduce:
- Scryfall card database
- Individual card gallery
- Card artwork browsing
- Set completion tracking
- Card market values
- Deck building
- Complex UI animations

Those features belong to later releases.

The Collector design should establish a reusable foundation for them without implementing them prematurely.

## 14. Acceptance criteria

Before reporting the visual work complete:

- All existing screens use the approved theme.
- The selected antique-gold palette is consistent.
- Navigation works and has visible active states.
- Inputs, counters, dialogs, and buttons share a consistent design.
- Windows layouts are usable at different window sizes.
- Android layouts remain responsive.
- The CardVault brand appears consistently.
- All text is readable with adequate contrast.
- No placeholder statistics are presented as actual collection data.
- Functional V0.1.1 features remain intact.
- No existing user data is deleted or overwritten.
- No V0.2 features have been introduced.

## 15. Deliverables

Provide:
- Implemented Flutter theme and reusable UI components
- Updated Dashboard, Add Booster, History, and Settings screens
- App icon and branding assets where practical
- Screenshots of the Windows interface
- Android screenshots or emulator captures
- Summary of completed changes
- Any limitations requiring future artwork or design refinement
- A focused visual and functional regression test checklist

**Priority:** Deliver a polished, cohesive, usable CardVault V0.1.1 without delaying core booster-tracking functionality for unnecessary visual effects.