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
- **Icons: Glyphfolk only**, thin outline, drawn in code at stroke 1.3
  (`Glyph`/`GlyphIcon` in `JotfolkDesign`). Pick the most minimal variant. If an icon is
  missing, **ask the owner**: they add it to Glyphfolk within minutes.
  - Chosen: bell = `bell-classic`, search = `search-soft`.
  - No SF Symbols anywhere visible. The back button is `Glyph.chevronLeft` (see `BackButton.swift`).
  - In toolbars use `Glyph.x.image(size:)`, not a custom view (toolbars then show the title text).
- Liquid Glass for floating chrome (tab bar, jot bar, editor toolbar); content stays on paper.
- Blue accent only for what is active or important. No colored card headers.

## Architecture in one breath

SwiftUI multiplatform app (iOS/macOS 26), single target `Jotfolk`, plus local package
`Packages/JotfolkKit`: `JotfolkCore` (pure logic: fractional index, block editing rules,
rich text runs), `JotfolkData` (SwiftData `SchemaV1`, CloudKit-safe; repositories),
`JotfolkDesign` (theme, glyphs). Tests use Swift Testing. Icons are generated from
`brand/glyphfolk/subset.json` by `scripts/generate_glyphs.py`.

## Building on the owner's Mac

Project: `~/Developer/jotfolk` on the Mac mini. Always set
`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` (Xcode 27.2), including for
`xcrun devicectl`.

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

**State of the Mac copy (12 Dec):** detached at `fb9048b`, with uncommitted edits that equal
commits `6afe72a`, `dd0de3f` and `9839cf9` (toolbar import, sample pages, chart fix), plus an
untracked `Jotfolk/Jotfolk.xcodeproj/` (Xcode window state, harmless). To move it to a newer
commit, discard those edits first. The iPad still has an old build (`684f6a1`).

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
  store, Jot's conversations and token counter, own templates, marketplace saves, name
  (`@AppStorage` via `.defaultAppStorage`) and reminders. The first account to sign in on a
  device keeps the data from before accounts, in place; others live under
  Application Support/Accounts/<user id> with a `com.jotfolk.account.<user id>` defaults suite.
  `AccountSpaces` closes one and opens the other when the signed-in user changes.

## Next

- An "expand" icon is missing from the Glyphfolk subset: ask the owner if wanted.
- **iPad, rest (owner picks the order):** keyboard shortcuts and ⌘ menu, several windows /
  Split View / Stage Manager, drag and drop, trackpad hover and reading width, PDF notes.
- Canvas follow-ups: handwriting search (`recognizedText`), thumbnails for the Mac.
- Possible follow-ups for reminders: "Done" and "Snooze" buttons on the notification.
- **Package B, rest:** page progress, tasks per person.
- Then D (weekly schedule + exam countdown), E (flashcards from toggles + spaced repetition),
  F (share to Jotfolk). C (databases) and templates are done; iCloud sync waits for the paid
  developer account.
- Excluded by the owner: widget and Siri.
