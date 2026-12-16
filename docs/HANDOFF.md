# Jotfolk — handoff notes

Notes for anyone (human or Claude) picking up work on Jotfolk. Read `docs/PLAN.md` for the
full product plan and `brand/identity.html` for the visual identity.

## The owner and how they work

- Speak **Spanish** to the owner; write code, comments and commits in **English**.
- They test on their **iPhone** (iPhone 17 Pro Max) right now. Everything must also work on
  iPad and Mac; iPad + Apple Pencil gets its own optimization pass later.
- Before each part: say what will be built and how much work it is, then wait for a yes.
  Build in small parts they can try on the phone.
- **Every new feature or improvement ships with sample content** so they can see how it looks
  on the phone (their words: "cuando haya funciones nuevas o mejoras de algo hayan ejemplos").
  Add it as an add-on seed in `SampleContent.swift` under its own `UserDefaults` key and fixed
  UUIDs, so installs that already have the samples get it too, once (see `dueDatesKey`).
- They want real usefulness, not features for their own sake: think "a medicine student"
  and "someone running work projects".
- Free Apple developer account: iCloud sync comes last; device builds expire after 7 days.

## Design rules (agreed, do not drift)

- Calm, minimal, typographic; the spirit of Claude/Notion without copying their look or assets.
- **Icons (changed 16 Dec, the owner's call):** native **SF Symbols in outline** in every bar,
  menu, the tab bar and the redesigned screens; never filled (`checklist.unchecked`, not
  `checklist`). Toolbar buttons are the system's own, at native size (back, ⋯, +, close X with
  `Button(role: .close)`). **Glyphfolk stays** for the icons people choose for their pages and
  the few with no Apple match (Heading 1–3).
- Tab bar (iPhone): icons only, no labels: Apple Music's house (drawn to match, outline),
  Today, Pages, the assistant's **light bulb** (`lightbulb`, `lightbulb.max` when open) and a
  separate + that opens the Create sheet.
- **The assistant has no name and no cat** (no "Jot" anywhere visible). Its sign is the light
  bulb, in watercolor only in Details and the Today celebration.
- Liquid Glass for floating chrome (tab bar, editor toolbar, the assistant's field);
  content sits on one white page (`Theme.page`) everywhere, with neutral grays.
- **Palette (16 Dec, the user's own screenshots):** accent a clear social blue (`#2962CD`
  light, `#3D82F0` dark) only for what is active or important; `Theme.accentTint` `#C0DAFD`
  for the person's chat bubbles; `Theme.accentWash` `#EDF4FE` for the current row; page
  `#FCFCFC`, paper `#F4F4F4`, cards white, cool grays (ink `#111217`, graphite `#676A71`).
  Overdue and destructive in crimson (`Theme.overdue` `#B93A45`). No colored card headers.
- **Calm and premium (the 16 Dec redesign, after Craft and ClickUp):** plain gray section
  headings, quiet rows straight on the page, **no boxes or cards for lists, no hairlines**,
  generous air, one important thing per screen. Liquid Glass is the system's own (bars, tab
  bar, sheets, glass buttons), used where it helps and never glass over glass. Watercolor only
  where it means something: empty states, celebrations, the activity map in Account, a
  project's language bar. Every screen has been through it (Home, Today, Pages, Account,
  notifications, the assistant, Create, page interiors). No redesign may remove a function.
  Keep Reduce Motion (everything goes through `jfMotion`; haptics through named tokens).
- Two glyph stroke weights: 1.3 inside content, `GlyphStroke.bar` (1.75) for bars and tabs.
- Design tokens live in `Polish.swift` / `Motion.swift` (sizes, radii, paddings, animations):
  use them, not raw numbers.

## Architecture in one breath

SwiftUI multiplatform app (iOS/macOS 26), single target `Jotfolk`, plus local package
`Packages/JotfolkKit`: `JotfolkCore` (pure logic: fractional index, block editing rules,
rich text runs), `JotfolkData` (SwiftData `SchemaV1`, CloudKit-safe; repositories),
`JotfolkDesign` (theme, glyphs). Tests use Swift Testing. Icons are generated from
`brand/glyphfolk/subset.json` by `scripts/generate_glyphs.py`.

## Building on the owner's Mac

Project: `~/Developer/jotfolk` on the Mac mini. Always set
`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` (Xcode 27.3), including for
`xcrun devicectl` and `xcrun simctl`.

```
xcodebuild -project Jotfolk.xcodeproj -scheme Jotfolk -configuration Debug \
  -destination 'generic/platform=iOS' -derivedDataPath build/DeviceDerivedData \
  -allowProvisioningUpdates DEVELOPMENT_TEAM=KMBMKQQ2A2 CODE_SIGN_STYLE=Automatic \
  PRODUCT_BUNDLE_IDENTIFIER=com.jotfolk.app.dev build
xcrun devicectl device install app --device <iPhone UDID> build/DeviceDerivedData/Build/Products/Debug-iphoneos/Jotfolk.app
xcrun devicectl device process launch --device <iPhone UDID> --terminate-existing com.jotfolk.app.dev
xcrun devicectl device capture screenshot --device <iPhone UDID> --destination build/shot.png
```

Package tests: in `Packages/JotfolkKit`,
`xcodebuild test -scheme JotfolkKit-Package -destination 'platform=macOS'`.

Device builds use `com.jotfolk.app.dev` so the real id `com.jotfolk.app` is not tied to the
free account. Uninstalling the app wipes its data; first launch seeds the samples.

**State of the Mac copy (16 Dec):** `~/Developer/jotfolk` on branch
`claude/great-gauss-ld6swl` at `e7abf88`, clean except `supabase/.temp/` (never commit it).
The Mac joins cloud sessions through the Claude desktop app's Remote Control (folder
`~/Developer`); the Claude Code login on the Mac must be the same Claude account as the
session, or the attach is refused (`claude_code_other_account`).

**Branches:** the owner moved to another Claude account on 15 Dec. All work up to then is in
`claude/kind-meitner-rr7lvl`; work since is on `claude/great-gauss-ld6swl` (draft PR #1, base
`claude/zen-ritchie-aa4525`). Other sessions (Claude Duet) sometimes push small branches:
read their diff, then merge them into `claude/great-gauss-ld6swl`.

**How this account works with the phone:** install with `devicectl device install` and **do
not relaunch** or screenshot the phone (the owner is usually using it); verify in the
simulator instead (iPhone sim `7F2B1888-4B98-4C91-B2AB-7EE971E39AD3`, iPhone UDID
`00008150-000A7C5C0CD2401C`). Before committing, undo Xcode's own churn:
`git checkout -- Jotfolk.xcodeproj/project.pbxproj Jotfolk/Resources/InfoPlist.xcstrings`.
Spanish strings go into `Localizable.xcstrings` by script; write it back with
`json.dumps(..., ensure_ascii=False, indent=2, separators=(',', ': '))` or the whole file
reformats.

**Debug launch arguments** (debug builds, for screenshots without tapping): `-screenshots`
(local space with samples, no account), `-tab`, `-openPage`, `-openJot`, `-openTrash`,
`-search`, `-homeSheet`, `-pageSheet <name>`, `-dbView <type>`, `-dbSettings`, `-sampleChats`,
`-shareDemo`, `-aiDemo`, `-codeDemo`, `-markdownDemo`, `-pageWriting`, `-create
project|todo|reminder`, and for code projects `-projectMap`, `-projectHistory` (adds three
sample restore points), `-projectPoint`, `-webPreview`, `-webConsole`, `-webBroken`,
`-webCheck` (prints check_web's answer for the page as it is and with two planted mistakes),
`-openJot review` with `-reviewSheet` (a review card for the sample calculator).

## Done so far

1. Project base: page tree, trash, home, icons, bilingual strings.
2. Design base: iPhone tab bar (Home · Pages · Search) with Liquid Glass, jot bar, minimal home.
3. Block editor (2A): typing flow, Markdown-style shortcuts, glass toolbar over the keyboard.
4. Package A: bold/italic/highlight/strikethrough, undo/redo, `@` page links, photos and
   camera, reorder blocks.
5. Sample content: "Empieza aquí" guide, "Medicina · 2.º curso" and "Trabajo" spaces
   (`SampleContent.swift`, chart drawn in `SampleArtwork.swift`).
6. Jot bar hidden inside pages (`tabViewBottomAccessory(isEnabled:)`, iOS 26.2+). Tested on iPhone.
7. Package B, part 1: due dates on to-dos and a Today
   tab. The day lives in the block's JSON payload as `"yyyy-MM-dd"` (`Block.dueDay`,
   `DueDay` in `JotfolkCore`), so no schema migration. Set it from the editor's ⋯ menu or the
   chip under a dated to-do; `TodayView` lists overdue, today, tomorrow, next 7 days, later,
   with swipe to postpone. Built and installed on the iPhone without errors.
8. Due-date samples (add-on seed `dueDatesKey`, runs once on existing installs too): a
   "Mi semana" page plus "Pendientes de clase" (under Medicina) and "Tareas del lanzamiento"
   (under Trabajo), with dates relative to the day they're created so every Today section
   has tasks; a "Fechas y Hoy" section in the guide for fresh installs. Built and tried.
9. Package B, part 2: reminders. A dated to-do can
   carry a time (`"remind": "HH:mm"` in the payload, `Block.reminderTime` / `ReminderTime` in
   `JotfolkCore`); clearing the date clears it. Set from the ⋯ menu or the date chip (9:00,
   13:00, 18:00 or any time). `ReminderScheduler` (app target) rebuilds the pending local
   notifications from the store at launch, after each save and after reminder edits (soonest
   60, iOS caps at 64); a tap opens the page via `AppModel.pendingPageID`. Samples: add-on
   seed `remindersKey` adds four reminder tasks to "Mi semana", the first a few minutes after
   launch. Built and tried.
10. Package B, part 3 (built and installed on the iPhone): repeating to-dos. Rules every
   day, every weekday, every week, every month (`RepeatRule` in `JotfolkCore`, payload
   `"repeat"`: `daily` · `weekdays` · `weekly-<weekday>` · `monthly-<day>`; weekly and monthly
   keep their anchor so a postponed task doesn't drift, and the 31st clamps to short months).
   Checking one off (`toggleDone`) moves it to its next day, skipping days already over, and
   leaves it open with its reminder. Set from the ⋯ menu or the date chip; picking a new date
   re-anchors it. Samples: add-on seed `repeatsKey` adds one of each kind to "Mi semana".
11. iPad, part 1 (built and installed on the iPad): handwriting canvases (PLAN part 4).
   A `.canvas` block (insert from + › Canvas) holds a `PageCanvas` with a PencilKit drawing.
   Every canvas is 768 canvas points wide (`CanvasMetrics`) and shown scaled to fit, so notes
   look the same on any device. Inline the drawing policy is Pencil-only (a finger scrolls
   the page); writing brings up `PKToolPicker`. On iPhone a tap opens it full screen, where a
   finger draws and two fingers scroll. Writing near the bottom grows it; a handle under it
   resizes it; ⋯ has paper (blank/lined/grid/dots), make taller, delete. The Mac shows the
   drawing as a picture. Stroke saves are kept out of the page's undo (PencilKit has its own).
   Backspace after a canvas no longer deletes it. Samples: add-on seed `canvasKey` adds
   "Tema 3 · Apuntes a mano" under Medicina › Fisiología, with an ECG and the heart sounds
   drawn as real strokes (`SampleSketch`, a tiny single-line stroke font).
12. Jot, the AI assistant (built and installed on the iPhone). The bar above the iPhone
   tab bar is now "Ask Jot" (es: "Pregúntale a Jot"); quick jotting moved to the existing +
   (new page). ✦ in a page's toolbar and on Home opens Jot: a sheet on iPhone, an
   `.inspector` side panel on iPad and Mac (⌘J). Jot calls Gemini `generateContent` with
   function calling (`GeminiClient`, default model `gemini-3.6-flash`, editable). Turns are
   kept as raw `JSONValue` and sent back verbatim (thought signatures). Tools live in
   `JotfolkData/AssistantTools` (search_notes, read_page, list_tasks, create_page,
   add_blocks, create_task) and every write returns an `AssistantChange` shown as a card with
   Open and Undo (undo removes only what Jot created). Quiet: no messages on its own, only
   suggestions in the empty state. **Key:** for personal testing only, pasted in Jot › ⋯ ›
   Gemini Key and kept in the Keychain (`KeychainStore`), never in code or git. For real users
   the key must live on a server and the app talk to that. The Mac sandbox got
   `ENABLE_OUTGOING_NETWORK_CONNECTIONS`. Samples: an example conversation in the empty panel
   and add-on seed `assistantKey` adds the "Conoce a Jot" guide page.
13. Jot, polish (not yet built when written): answers stream for real
   (`streamGenerateContent?alt=sse`); `StreamedTurn` joins the streamed parts into one turn
   for the history. While Jot works it shows its real steps: Thinking (with the headline of
   Gemini's thought summary, `thinkingConfig.includeThoughts`, turned off for the session if
   a model refuses it), one step per tool call ("Buscando «examen» en tus notas", "Creando la
   tarea «…»"), then Writing with the text appearing live; the stop button cancels the
   request. Finished answers fold their steps into "N pasos". The send button sits in a
   circle with equal 6-pt insets (one line = a capsule); the header's ⋯ and Done are Liquid
   Glass; the field floats over the conversation (`safeAreaInset`) and new messages, steps
   and cards animate in without jumping.
14. Jot's face (not yet built when written): `JotCat` in JotfolkDesign, an original cat drawn
   in one outline at Glyphfolk weight, animated with `TimelineView` and blended between
   moods (idle, thinking, reading, writing, happy, sleeping, sad). Moods come from the real
   step (`Step.activity`); happy or sad shows for a moment after an answer. It is in the
   iPhone bar (napping without a key), the panel header once a conversation starts, a big
   greeting on the empty panel, and the toolbars as a still template image
   (`JotCat.image()`). Sample: ⋯ › Jot's Moods shows every face alive. Reduce Motion stills it.
15. Groq as a second provider (not yet built when written): ⋯ › Jot Settings picks Gemini or
   Groq, each with its own Keychain key (`KeychainStore.key(for:)`) and model. Groq defaults
   to `openai/gpt-oss-120b` (reliable tool calls, streams its reasoning with
   `include_reasoning`, `reasoning_effort: low`). History stays in Gemini's format;
   `ChatCompletions` (JotfolkCore, tested) translates it to Chat Completions and turns the
   streamed chunks back into Gemini parts, so steps, tools and stop work the same.
   `AssistantFailure` names the provider and shows the server's message. Switching provider
   starts a new conversation. The panel's Done button is gone: the sheet closes with a swipe.
16. OpenRouter as a third provider (not yet built when written). Groq and OpenRouter share
   `ChatCompletionsClient` (endpoint and reasoning settings per provider). OpenRouter
   defaults to `anthropic/claude-haiku-5.5`; Jot Settings lists a few tool-friendly models to
   tap, and any id can be typed. Reasoning uses `reasoning: {effort: low}`; streamed
   `reasoning_details` are joined and sent back on the next turn (Claude and Gemini through
   OpenRouter need them after a tool call). HTTP 402 (no credits) has its own message.
17. Cloudflare Workers AI as a fourth provider (not yet built when written). Same
   `ChatCompletionsClient`, at `api.cloudflare.com/client/v4/accounts/{id}/ai/v1/chat/completions`
   with a Bearer token. It needs an account ID too: Jot Settings shows an Account ID field
   for Cloudflare, saved in the Keychain beside the token (`cloudflare-account-id`), and
   `hasKey` is only true with both. Default model `@cf/zai-org/glm-4.7-flash` (function
   calling, streaming, reasoning, and one of the cheapest in Neurons). The free plan is
   10,000 Neurons a day, reset at 00:00 UTC; that error gets its own message with the reset
   time. The reader now also takes `reasoning_content`, tool calls without `index`, and
   arguments sent as an object. Unverified: the exact streamed field names and error text
   from Workers AI's compatibility endpoint.
18. Jot asks, and asks first (not yet built when written: written in a Linux session; the
   pure logic in JotfolkCore was compiled and tested there with Swift 6.2, the app and
   JotfolkData were not). Three new kinds of reply, shown **above Jot's field**, which stays
   usable (typing answers in your own words):
   - **Options** (`ask_choice`): capsules to tap; with `multiple`, pick several and Send.
   - **Forms** (`ask_form`): text, long text, number, date, time and choice fields, with
     required ones checked before sending. `AssistantQuestion` (JotfolkCore) cleans whatever
     the model sends (repeated or empty options, loose type names, starting values that
     don't fit) and builds the result that goes back.
   - **Permissions**: the app (not the model) decides, in `AssistantPermission` and
     `AssistantTools.permission(for:)`. Reading, asking and creating go ahead; adding to a
     page that isn't open, changing a to-do (`update_task`, new) and moving a page to the
     Trash (`trash_page`, new) ask Allow / Don't Allow. "Always Allow" lets that tool through
     for the rest of the conversation, never for the Trash. Both new tools have cards with
     Undo (a to-do goes back to its saved `TaskSnapshot`; a page comes back from the Trash).
   How the wait works: the model turn's calls get their results one by one
   (`AssistantModel.PendingTurn`); when one needs the person the answer ends and the turn is
   saved with the conversation (so it survives closing the app); their reply becomes that
   call's result and Jot goes on in a new answer. Typing while something waits is the reply.
   Two person turns in a row are merged into one (`appendUser`), so every service accepts the
   history after a failure. `list_tasks` now gives each to-do's id.
   **Token counter**: both clients send the request's `TokenUsage` as a last stream part
   (Gemini `usageMetadata`; Chat Completions `usage`, Groq's `x_groq.usage`; OpenRouter gets
   `usage: {include: true}`). Each answer shows it next to its steps ("3 steps · 4s · 1.2K
   tokens"); Jot Settings › Usage shows today, the last 7 days, this conversation and each
   service, kept in `UsageLedger` (UserDefaults, five weeks). The point: real numbers to set
   the limits of the free and paid plans. Sample: `AssistantSamples` adds once a saved
   conversation "Ayúdame a preparar el examen de Fisiología" with a form, options and a
   permission (key `jotfolk.didSeedSamples.assistantQuestions.v1`). **First build to do:**
   compile on the Mac, run JotfolkKit tests, then try on the iPhone: ask "Ayúdame a preparar el
   examen de Fisiología" and "Marca como hecha la tarea de repasar Krebs".
19. Study mode: quizzes in Jot's bar (same caveat as 18: JotfolkCore compiled and tested on
   Linux, the app and JotfolkData not compiled yet). Jot reads the notes, may ask topic and
   format with `ask_form`/`ask_choice`, then calls **`start_quiz`** with its questions.
   `StudyQuiz` (JotfolkCore) cleans them: at most 30, multiple choice (2–6 options, answer
   given as text, letter or number, shuffled in a fixed way so it isn't always "A"), true or
   false, short answer and flashcards. The quiz runs **in the bar**, one question at a time
   (`QuizPanel`): multiple choice and true/false are checked by the app at once, with the
   explanation and Next; short answers show the expected answer after Check and the person
   says "La tenía bien / No la tenía"; flashcards flip with "Ver respuesta". Score and a thin
   progress bar on top; Finish stops early; typing in the field also ends it. Each answer is
   saved in `PendingTurn.studyAnswers` as it is given, so closing Jot doesn't lose the quiz.
   At the end the `StudyResult` goes back as the call's result and Jot comments (it is told
   not to repeat the score). In the conversation a `StudyResultCard` shows "3 de 5", the
   missed questions with their answers and source page, and **Guardar falladas como
   tarjetas**: `AssistantTools.saveReviewCards` makes a page of toggles ("Repaso · …") under
   the source page, with its card and Undo. Sample: a second saved conversation, a finished
   quiz on "Tema 3 · Ciclo cardíaco" (key `jotfolk.didSeedSamples.assistantQuiz.v1`). To try:
   open "Tema 3 · Ciclo cardíaco" and ask "Hazme 6 preguntas de este tema".

## Tables (simple, like Notion's)

A `table` block keeps its cells in the block's payload (`TableContent` in JotfolkCore: rows of
plain text, header row and column flags, at most 200 × 20), so stores need no migration. Insert
it from the editor bar's + menu. `TableBlockView` edits cells with SwiftUI text fields: Return
moves down (adding a row only after a filled last row), and while a cell is focused the glass bar
shows Row, Column and ⋯ (headers, delete) via `PageEditor.tableCell`. Search text and Jot read it
as Markdown; Jot can write one with `add_blocks`/`create_page` (type `table`, Markdown text), and
Markdown tables in Jot's chat answers render as tables.

## The Notion gap, closed (December 2026)

- **"/" menu** (`SlashMenu.swift`): typing `/` at a word start opens a glass list above the
  keyboard bar; it filters by word prefix (es/en keywords) and Return runs the first match.
- **Backlinks**: `BlockRepository.backlinks(to:)`, shown as "Linked from" under subpages.
- **Covers** (`PageCover.swift`): a photo or a preset gradient, stored as an Asset
  (presets as filename `preset:<name>`). ⋯ → Add Cover.
- **Export** (`PageExporter` in JotfolkData, `PageExport.swift`): ⋯ → Export → PDF or Markdown.
  The PDF is A4, laid out by WebKit so photos and canvas handwriting are included; embedded
  databases export as tables. Share sheet on iOS, save panel on the Mac.
- **PDFs** (`PDFBlock.swift`, `PDFRepository.swift`): + or /pdf imports from Files. Full-screen
  PDFKit; Write puts PencilKit over every page. Handwriting is kept per page in
  `PDFPageAnnotation`, so the file itself never changes. The Mac only reads them.
- **Databases** (`Jotfolk/Database/`, `DatabaseConfig` in JotfolkCore, `DatabaseRepository`):
  /database creates a `.database` page under the current one and embeds it (`databaseEmbed`
  block, shows 8 rows). Rows are `.row` pages (no parent; `ancestors` goes through the host).
  Properties: text, number, status, select, multi-select, date, checkbox, URL (relation is in
  the model but not offered). Views: table and board (drag cards between columns), each with
  filters, sorts, grouping and hidden properties in `ViewDefinition.config`. Jot reads rows.
- **Templates** (`Templates.swift`, `PageTemplate`, `TemplateRepository`): six built in (class
  notes, exam prep, meeting, weekly plan, journal, project), offered on blank pages and in
  ⋯ → Templates. "Save as Template" keeps the page's text shape in `Templates.json` on the
  device, not as pages, so templates never reach the sidebar, search, Today or reminders
  (`Page.isTemplate` stays unused).
- Known: in JotfolkDataTests, `seedingRunsOnce` traps and stops the run (also on commits from
  before this work), and `reminderSamplesReachEarlierInstalls` and the core test
  `growsOnlyNearTheBottom` fail. Run suites one by one with `--filter` meanwhile.

## Accounts and Jot's server (Supabase, December 2026)

- Supabase project `jotfolk` (see `supabase/README.md`). Signing in is required: the app shows
  `SignInScreen` (email, then the emailed code; 8 digits, `CloudConfig.emailCodeLength`) until
  someone is signed in. `CloudAccount` keeps the session in the Keychain and renews it.
- Jot talks only to the `jot` edge function (`JotClient`), which checks the session and the
  daily allowance, and calls Cloudflare Workers AI with the server's own key (Gemini as a
  fallback, chosen by the function's secrets). The person's own keys, the service picker and
  `GeminiClient` are gone (items 12-17 above are history); old keys are removed from the
  Keychain on first launch. Jot Settings shows only the allowance and the token counter.
- Google and GitHub sign-in (`CloudAccount.signIn(with:)`): PKCE, the system's sign-in sheet
  (`webAuthenticationSession`, ephemeral, so it asks for the account every time), back through
  `jotfolk://auth-callback` (must be in Supabase's Redirect URLs).
- One account at a time; each has its own data on the device (`AccountSpace`): SwiftData
  store, Jot's conversations and token counter, own templates, name
  (`@AppStorage` via `.defaultAppStorage`) and reminders. The first account to sign in on a
  device keeps the data from before accounts, in place; others live under
  Application Support/Accounts/<user id> with a `com.jotfolk.account.<user id>` defaults suite.
  `AccountSpaces` closes one and opens the other when the signed-in user changes.

## Sync (December 2026)

- Every page, block, canvas, database piece, file and Jot conversation is a row in
  `sync_records`. A device pushes what changed (read from SwiftData's history, skipping its own
  sync saves) and pulls what came after the last `seq` it saw. Files go to the private
  `user-files` bucket, named by SHA-256.
- Conflicts: each change carries the server version it was made on; if another device changed
  the record meanwhile the app merges field by field, block text word by word and formatting
  letter by letter. Where both changed the same words, the other version stays as a block right
  after it with Keep / Discard.
- Live: a private Realtime channel per account (`user:<id>`) says when to pull, and shares which
  page each device shows ("also open on your iPad"). Pull to refresh on every list.
- `/reset` to Jot zeroes today's usage for developer accounts (`profiles.is_developer`).
  **Provisional: remove before launch.**

## Collaboration (December 2026)

- **Sharing:** a page (and everything inside) stays its owner's; members (viewer, commenter,
  editor, admin) read it by RLS and editors write with `sync_push_v3`. Invites by email wait
  until that account signs in; links via the `share-link` function → `jotfolk://share/<token>`.
  Admins look after people and the link; only the owner makes admins or stops sharing.
  "Shared with Me" in Pages, view-only banner, "Lucía is here" presence on shared pages.
- **Comments and mentions:** threads on a page or a block, resolve, edit, @mentions of the
  page's people; mentions, answers and assignments land in the bell (`activity`).
- **Person property** in databases (people kept as the property's options, so no schema
  change), "Me" filter, and **Assigned to You** in Today and the bell.
- **Publish to Web:** the app uploads an HTML copy to the public `published` bucket and the
  Worker in `web/` serves it at `/p/<slug>` with a policy that runs nothing.
- **Forms:** a database view that asks questions and adds a row per answer; a form can get a
  public link (`/f/<slug>` on the Worker), answers wait on the server until the owner's app
  turns them into rows.

## Connect AI: Jotfolk as an MCP server (December 2026)

Other AI apps (Claude, ChatGPT, anything that speaks MCP) can use a person's notes.
- In the app: Account › App › **Connect AI** makes a private link
  `https://jotfolk-web.flow-api.workers.dev/mcp/<64 hex key>` (`AIConnectionsAPI`), shown
  once with the steps to add it; the list shows and removes links. A **Can Edit** switch (off
  by default) makes a link that writes. `jotfolk://page/<id>` (how the AIs cite pages) opens
  the page.
- Server: Supabase keeps only a hash of each key (`mcp_keys.sql`, `mcp_write.sql`); its read
  functions answer only what the owner can read in the app (no trash, no templates).
- Worker (`web/src/mcp.js`): stateless Streamable HTTP, one POST per JSON-RPC message, plain
  JSON answers; GET answers 405 (allowed by the spec: no server stream). Read tools: `search`,
  `fetch` (pages as Markdown, databases as tables), `recent_pages`, `open_tasks`. Edit links
  add `create_page`, `append_to_page`, `add_task`, `complete_task`: nothing deletes, moves or
  rewrites, databases, trash and repeating to-dos are refused, 30 writes a minute. Writes go
  into `sync_records` with a new seq, so devices show them at once.
- A POST to the site's root (an AI app given the bare address) answers a JSON-RPC error that
  points to Connect AI instead of a bare 405.
- Tests: `node web/test/index.test.mjs` and `node web/test/mcp.test.mjs`. Deploy from `web/`
  with `npx wrangler deploy` (Cloudflare account of the owner).

## Other work from 13–15 December, in short

- **Notion import** (Account › On This Device › Import Pages): Markdown & CSV export, ZIP or
  folder, pages, databases, pictures, files; batches with progress, stop and undo.
- **Pages:** duplicate with subpages, select several blocks, find and replace, page history
  (versions on the device), keyboard menus; blank pages are deleted when left; code blocks with
  languages and syntax highlighting; alarms on to-dos (AlarmKit, "Ring as Alarm").
- **Databases:** formulas (engine in Core), relations, rollups, created/edited time, IDs,
  grouping and column calculations, timeline and chart views, date ranges, row templates,
  and/or filter groups, forms.
- **Jot:** edits pages in place (`edit_block`, `insert_blocks`, `delete_blocks`,
  `move_blocks`, `replace_text`) with one undoable card per page; visible plans
  (`update_plan`); reviews to accept one by one (`suggest_edits`); conversation memory; reads
  PDFs and photos (`read_document`, text taken on the device); creates and edits databases and
  starts projects; quizzes with flip cards and practice rounds on the device; names its
  conversations. On iPhone, Jot is a tab of conversations; on iPad and Mac a sidebar row and
  ⌘J. The Search tab is gone: Pages has its own search.
- **Removed:** the template marketplace (15 Dec, the owner's call; built-in templates stay)
  and people's own AI keys (Jot only talks to Jotfolk's server).

## Work on the second account (15–16 December)

- **Settings** behind Account, every option real (`Preferences.swift`, `Library/Settings/`):
  appearance, first weekday, usual reminder time, alarms by default, done tasks in Today,
  what the bell shows, vibration, AI links / published pages / public forms in one place,
  trash emptied after 30 days. Account has a profile with an activity map (18 weeks of
  watercolor drops), streak and counts.
- **Mac:** several windows with their own navigation (⌥⌘N, ⌥⌘O), Quick Open (⌘K), back and
  forward (⌘[ ⌘]), Go menu, a Settings window (⌘,), sample page "Jotfolk en tu Mac".
- **Assistant:** the chat is the tab, conversations in a left drawer (pinned, today, …);
  suggestions from the person's own notes (studied in the background at most every 6 h,
  never on open); answers with "Answer ▸ | Sources", follow-ups, tables shown whole with copy
  and full view, save as page; the field is a Liquid Glass capsule that opens into a card.
  **OpenAI models** with the owner's own key (Keychain only; `reasoning_effort: none` retry).
- **Daily limit:** a server switch (`server_switches`, migration
  `20261226120000_server_switches.sql`, **not applied yet**) and, meanwhile, a provisional
  automatic reset for developer accounts. Both the reset and `/reset` go before launch.
- **Sync:** NUL characters are taken out before a push (Supabase refused the whole batch).
- **Muse's plan for the assistant doing real work** (note from 15 Dec), level 1 and fixes:
  `write_page` and code-block editing in place, no duplicate titles, a job's project scope,
  the plan kept with the conversation, one budget per job (20 steps, 200K tokens, one
  extension), a loop detector, and an objective `check` on every write (lines, balanced
  brackets, unclosed strings, placeholders); a piece checked complete can't be rewritten.
  Muse confirmed the tools work; the full calculator acceptance run is still to repeat.

## The code workshop (where we stopped, 16 Dec)

Projects are pages: a page whose subpages are named like files (`ContentView.swift`,
`index.html`) is a project, subpages without an extension are folders.

- **Phase 1 (`8fd3846`):** file types by name (`FileType`), the project panel (kind, language
  bar, stats, tree with line counts, Map of what each file declares and uses), code files as
  the page itself with line numbers and a current-line band (iPhone and iPad; the Mac editor
  has none yet), + › Code Project with templates (SwiftUI app, web page, Python script,
  empty), ZIP import and export, Swift Playgrounds export (`.swiftpm`, tested: the sample
  "Calculadora" builds and runs), README written from the files, assistant tools
  `project_tree`, `read_file`, `write_file` by path.
- **Phase 2 (`e7abf88`), all on the device:**
  - Live web preview (`WebRuntime.swift`, `WebPreviewSheet.swift`): files served from the
    project at `jotfolk-project://<id>/<path>`, a glass console with errors by file and
    line and missing files, live reload on edits, Ask to Fix.
  - `check_web` for the assistant: runs the page off screen and answers real errors with file
    and line, missing files, title, element count, visible text. Verified in the simulator.
  - Restore points (`ProjectHistoryStore`, local JSON per project in the account's history
    folder, newest 40): before the assistant first writes in a project in an answer, by hand,
    and before going back. History sheet with line diffs (`LineDiff` in Core, `DiffView`).
  - A review card under answers that changed a project: Review (per-file diffs, undo one
    file), Accept, Undo All (`ProjectReview.swift`).
  - Sample web project "Acuarela" (watercolor drops on paper).
- **Not built, on purpose (they need servers, the owner said no):** compiling Swift, running
  Python, running tests of a project, long jobs with the app closed.
- **Proposed next:** the GitHub bridge, on the device (token in the Keychain): push a project
  to a repository and pull it back, so work started by the assistant can be continued in
  Claude Code on the Mac. Also: Muse tries "Acuarela" and repeats the calculator run.
- Not verified yet: tapping Go Back / Undo / Ask to Fix for real, live reload while editing,
  a real assistant turn that keeps a point and calls check_web, the Mac look.

## Next

- **Muse's plan, rest:** level 2 (re-read before marking done, symbols defined across files,
  contract first), level 3 recipes as pages (export is done), level 4 Foundation Models on
  the device with a fallback to the server.
- **Public profile** (part 2 of Account): @username, bio, public page of published pages;
  needs a Supabase migration (the Supabase CLI on the Mac is logged into another account).
- Mac deliveries 2 (quick capture from any app, menu bar icon, Handoff, Spotlight) and 3
  (drag and drop, context menus everywhere, print, focus mode, text size).
- Small: settings sub-screens still show watercolor patches with Glyphfolk icons (could go to
  Apple symbols); line numbers in the Mac editor; `Jotfolk/Assistant/JotChatsParts.swift` is
  unused; the sample page "Tu asistente" only reaches new installs.
- Known test issues: the sample-pages tests hang inside PencilKit when run outside the app;
  an old reminders sample test records 3 failed expectations.
- **iPad, rest (owner picks the order):** keyboard shortcuts and ⌘ menu, several windows /
  Split View / Stage Manager, drag and drop, trackpad hover and reading width, PDF notes.
- Canvas follow-ups: handwriting search (`recognizedText`), thumbnails for the Mac.
- Possible follow-ups for reminders: "Done" and "Snooze" buttons on the notification.
- **Package B, rest:** page progress (tasks per person is done: person property, Assigned to You).
- Then D (weekly schedule + exam countdown), E (flashcards from toggles + spaced repetition,
  the owner said "para luego"), F (share to Jotfolk).
- Excluded by the owner: widget, Siri and a template marketplace.
- Before launch: apply the `server_switches` migration and turn the limit on, remove the
  automatic reset and `/reset`, own SMTP for sign-in emails, check that every migration in
  `supabase/migrations` is applied on the project, and turn `Features.ownTemplates` on once
  own templates sync.
