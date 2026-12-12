# Jotfolk

Native notes and productivity app for iPhone, iPad and Mac: typed blocks and Apple Pencil
handwriting on the same page, databases with views, study and work templates.
From the makers of Glyphfolk.

- Product and technical plan: [`docs/PLAN.md`](docs/PLAN.md) (Spanish)
- Brand identity: [`docs/BRAND.md`](docs/BRAND.md), visual board in [`brand/identity.html`](brand/identity.html)

## Requirements

- Xcode 26 or later (developed with Xcode 27.2)
- iOS / iPadOS / macOS 26 or later

## Run

1. Open `Jotfolk.xcodeproj`.
2. Pick the **Jotfolk** scheme and an iPhone or iPad simulator, or **My Mac**.
3. Run (⌘R). The scheme launches the app in Spanish; change *App Language* in the scheme to try English.

No Apple Developer team is needed for the simulator or the Mac. iCloud sync will need one.

From the command line:

```sh
xcodebuild -project Jotfolk.xcodeproj -scheme Jotfolk -destination 'platform=iOS Simulator,name=iPhone 18 Pro' build
```

## Layout

```
Jotfolk/                    App target (SwiftUI): app entry, sidebar, home, page, trash
  Resources/                Asset catalog (app icon, accent color) and String Catalog (en, es)
Packages/JotfolkKit/
  Sources/JotfolkCore/      Pure Swift: fractional ordering keys, model kinds
  Sources/JotfolkData/      SwiftData schema (CloudKit-ready), repositories, welcome content
  Sources/JotfolkDesign/    Design tokens and Glyphfolk icons
  Tests/                    Swift Testing suites
brand/                      Logo, app icons, identity board, Glyphfolk icon subset
scripts/                    Asset generators
```

The app target uses a synchronized folder: new files under `Jotfolk/` join the target automatically.

## Tests

```sh
cd Packages/JotfolkKit
xcodebuild test -scheme JotfolkKit-Package -destination 'platform=macOS'
```

## Icons

App icons are Glyphfolk outline icons (24 × 24, 1.5 pt stroke). To add one, put its name and SVG
markup in `brand/glyphfolk/subset.json` and run `python3 scripts/generate_glyphs.py`.
