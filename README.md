# Jotfolk

A native notes and productivity app for iPhone and iPad: pages of typed blocks and Apple Pencil
handwriting, databases, spreadsheets, whiteboards, code, a calendar, widgets, and Jot, an agent
that does the work in the app itself, where you see it. From the makers of Glyphfolk.

- How it's built and how to work on it: [`docs/HANDOFF.md`](docs/HANDOFF.md)
- The server (Supabase): [`supabase/README.md`](supabase/README.md) · The web (Cloudflare): [`web/README.md`](web/README.md)
- Brand: [`docs/BRAND.md`](docs/BRAND.md) and [`brand/identity.html`](brand/identity.html)

## Run

Xcode 27 or later; iOS and iPadOS 26 or later. Open `Jotfolk.xcodeproj`, pick the **Jotfolk**
scheme and a simulator, and run. The scheme launches in Spanish; the app is in Spanish and English.

```sh
xcodebuild -project Jotfolk.xcodeproj -scheme Jotfolk -destination 'platform=iOS Simulator,name=iPhone 18 Pro' build
```

## Layout

```
Jotfolk/                     The app (SwiftUI). A synchronized folder: new files join the target.
  App/                       Start, accounts, sync, the agents' stage, sounds, reminders
  Assistant/                 Jot and the agents: threads, tools, what they show
  Home/  Library/            Home and its widgets; Projects, Calendar, Account, Settings
  Page/  Database/           Pages, blocks, sheets, boards, code; databases and their views
  Resources/                 Icon, colors, sounds, texts (en, es), Python for code notes
Packages/JotfolkKit/
  Sources/JotfolkCore/       Pure Swift: rules, formats, parsing. No Apple frameworks
  Sources/JotfolkData/       SwiftData schema, repositories, sync engine, the agents' tools
  Sources/JotfolkDesign/     Colors, type, motion, Glyphfolk icons, the agents' cursors
  Tests/                     Swift Testing
supabase/                    Database migrations and edge functions
web/                         Published pages, public forms and the MCP server
brand/  scripts/  assets/    Icons and sounds, and what generates them
```

## Tests

```sh
swift test --package-path Packages/JotfolkKit
node --test supabase/functions/agents/*.test.ts supabase/functions/jot/*.test.ts web/test/*.test.mjs
```

App icons are Glyphfolk outline icons (24 × 24, 1.5 pt stroke). To add one, put its name and SVG
markup in `brand/glyphfolk/subset.json` and run `python3 scripts/generate_glyphs.py`.
