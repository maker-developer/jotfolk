# Working on Jotfolk

For anyone, person or agent, who picks this up. What the app is today, how it holds together and
what has to stay true. History is in git, not here.

## Where it is now — 2026-12-25

- **The tools at every page's foot are Liquid Glass** (`GlassFoot.swift`, 2026-12-25): the owner saw that the database's, the spreadsheet's and
  the presentation's were still an opaque strip with a line over it. Now capsules of glass there and in the document's row over the keyboard, with
  what the page holds going on behind to the edge of the screen; a table's totals have their own. The spreadsheet draws itself, so it's told how much
  is covered (`SheetGrid.foot`) to keep the cell in hand in sight. Seen in the simulator, light, dark, writing and lying down. On the iPhone
  since 2026-12-25 (65760f8). The iPad is untried.
- **Calls that flow** (2026-12-25): the owner heard the voice repeat itself like a machine and tell things late (see “The voice is told facts”). On the
  iPhone since 2026-12-25 (22046e3); a part of it, `calls` and `jot`, waits to be published. Not heard yet with the real voice.
- **A page's sheet in Projects shows the page as it is** (`PagePreview`, 2026-12-25): the owner found them “all plain text”. Slides, cells with
  their charts, the document's sheet, a database's rows, code in its colors, photos, covers and tables (see “Previews”). On the iPhone since
  2026-12-25 (682bae5; cddcb1e left the app black at launch), without the extensions. The iPad is untried.
- **Jotfolk outside its icon** (2026-12-25): pages in the iPhone's own search, sharing to Jotfolk from any app, and calls and meetings in the Dynamic
  Island and on the Lock Screen (see “Outside the app”). All three allowed by a free Apple account. The last two are extensions and need Xcode to be
  signed in to sign them for the iPhone; until then the iPhone gets the build without them: on it since 2026-12-25 (6a70c59), with the search only.
- **An empty chat is the agent, large, and “What shall we do?”**, in the middle (`ThreadGreeting`, Jot's and every agent's, new ones too), asked by
  the owner on 2026-12-25: no instructions shown, nothing suggested, no quick actions for the open page or a file. `AssistantSuggestions` is gone, and with
  it the AI call it made in the background from their pages' titles. On the iPhone since 2026-12-25 (4102c00). The iPad is untried.
- **Real glass in the chats' field and the agents' search** (2026-12-25): the owner saw they weren't the system's Liquid Glass. The field's was
  tinted like the page and had a solid ground under it (`FieldGround`, gone) that cut the words in a line; the search was a white capsule.
  Now plain `.regular.interactive()`, with `FieldFade` starting inside the glass, and the list passing under the search. On the iPhone since 2026-12-25 (917f1ab). The iPad is untried.
- **A camera of its own** (2026-12-25): the owner said the one in the agents' chat didn't work (see “The camera”). On the iPhone since
  2026-12-25 (1ae81ab), and **not seen with a real camera** yet: the simulator has none.
- **Agents that do far more** (2026-12-25): pictures of their own in anything they make, 21 new things they can do, one memory of the
  person, a search of all that's been said, and going by themselves when something happens (see “What agents can do”). On the iPhone since 2026-12-25 (095b8e4);
  nothing of it seen yet with the real AI. **Jot has it all in the app; the others need the server's part, written and not run** (“To publish”).
- **Four places** (2026-12-25): Projects, Calendar, Agents, Account, and the +. Home, the widgets and the bell are gone for good,
  asked by the owner to have fewer screens (see “Four places”). On the iPhone since 2026-12-25 (d9cd33d).
  The server's part is written and **not run**.
- **On the iPhone before it** (047568f, installed 2026-12-25): the whole app calmed and put on one design system (see “The calm look”). Not
  looked at yet: the sign-in, the inside of tables, the lesson on Calendar and the map. Some dates in tables
  and templates still use the system's order.
- **On it since before** (f1c98f9): meetings and the map of Projects
  (see “Meetings and the map”).
- **Asked by the owner on 2026-12-24**: a spending cap per agent (“The daily limit” in “Who an agent is”), agents that react by
  themselves and one shared memory about the person that they see and can delete. All three are written; for agents other than Jot they need the server.
- **Before that** (b631876): the way back to the newest line in every thread (`JumpToLatest`; an agent's thread
  no longer pulls down whoever is reading further up), one details screen for every agent (see “Who an agent is”), one way to hang up at
  a time (thrown to a side, the drop takes the bar's with it: `CallButton.isTaken`), and up to the Calendar's full-width top (`CalendarBanner`, the same cut as `ShelfHero`),
  the evened icons (see “The icons”).
  Installed (473af09): the call thrown to a side and its red glass (see “How a call looks”).
  Installed too: the year in numbers (`MonthInDrops`) and the name written in Account told to Jot and the agents
  (`AppSense.person`, sent by the app in writing and on calls; before, calls said the sign-in's name). A run on its schedule has no
  app behind it, so it isn't told: that would be the server reading `profiles.display_name`.
- **Live on the server**: migrations up to `20270108120000_documents_and_slides`; `jot` v23 (211fca1), `agents` v30, `calls` v5,
  `calls-b` v3 (b40c400). Not published: `web` (the MCP server, to read slides).
- **To publish**, each with the owner's own yes and in this order: migrations `20270109120000_agent_daily_limit` and
  `20270109130000_pictures_in_pages`; functions `agents`, `jot` (both read `_shared/manual.ts`) and `calls` (`relay.ts`); only then migration
  `20270110120000_no_home_no_bell`, which erases `agent_cards` and `activity` for good. None of the SQL has run anywhere yet.
- **Next, agreed**: more templates and native functions for presentations; before launch, the list below.
- **To be confirmed with real use**: results told on a call past two minutes; several things asked in a row on a call; hanging up by
  voice and after 45 s; photos alone with the real model; Jot making documents and slides; files in the real Word and PowerPoint;
  the iPad for documents, slides and carrying.

## The owner

- Speak **Spanish** with them, briefly and plainly; code, comments and commits are in **English**.
- They try everything on their iPhone: after a change, build, install and say what to look at.
- Quiet design ("sin ruido visual"): one thing at a time, nothing said twice. Projects and
  Calendar stay as they are unless they ask.
- Nothing that was removed on request comes back: Home, widgets inside the app, the bell and its screen, “Work Now” in the agents' list, sharing what was said with an agent, a title or sound bars in its details, chat lists, "for you to continue" under
  answers, a "follow" button, buttons in or beside the agents' drop, people's own AI keys, a
  template marketplace.

## Who an agent is

- `AgentSheet` is the one screen for all: a new one, any agent, and Jot. No title. Shape, name, color, voice (`VoiceDial`), the
  week's usage (`AgentUsageCard`), and at the end Start Afresh and Delete. Nothing is kept until Save.
- **Jot has no priority**: it's only who's there on the first day. `Crew` keeps its name, its look, whether it's been deleted and from
  when each thread counts, as `CrewNote`: a `conversation` record of its own beside the thread's, so it needed nothing new on the server.
  Say `Crew.shared.jotName/jotLook` for Jot, and `Crew.shared.front` or `AppModel.ask` for whoever answers when nobody in particular is
  asked (the first agent, without Jot). `CursorLook.jot` is only for the app's own mark (sign-in, About, the celebration).
- **Start Afresh on an agent** hides its thread by date on every device, and the app tells it not to go by what's before. The server
  still keeps those runs and hands it the last eight, also on its schedule: to really erase them it needs a function there
  (`agent_forget`), with the owner's yes.
- **The daily limit** (in the usage card, none until picked): tokens read and written in the person's day, the same figure the bars
  show. At it a run gets its last word (`LAST_OF_THE_DAY` in `stretches.ts`: what's done, what's left), its schedule lets the time go
  by, and `agent_run` and other agents are refused. `agents.daily_tokens`, `agent_set_limit`, `agent_spent`, `agent_is_spent`. Raised
  meanwhile, the next wake sees it. It may go over by one request. Jot's is in `CrewNote.jotDailyTokens`, held by the app, by this
  device's count. The app hides the row for agents while the server doesn't know of limits (`Agent.takesLimit`).
  **Not deployed**: migration `20270109120000_agent_daily_limit` first, then `agents`. The SQL hasn't been run anywhere yet.
- Jot's usage is this device's; an agent's comes from its runs. `-atLimit` has both at their limit. `-details` opens the sheet, `-nobody` starts with everyone deleted,
  `-openJot agents -oldThread -scrolledUp` opens an agent's long thread away from its end;
  with `-screenshots` the voices are pretended.

## How it holds together

- `JotfolkCore` has no Apple frameworks and carries most of the tests. `JotfolkData` holds the
  SwiftData schema (`SchemaV1`), the repositories, the sync engine and the tools agents use.
- **One account at a time**, each with its own store, preferences and folder (`AccountSpace`).
- **Blocks** keep what's particular to their type as JSON in `payload` (`ModelAccessors.swift`):
  a day, a priority, a table, a sheet. A new field goes in `Payload` **and in its `CodingKeys`**;
  one left out compiles and is never saved (`everythingInThePayloadIsReallySaved` watches this).
  Fields a newer version wrote are kept by older ones.
- **Sync:** each page, block, value… is a row of `sync_records`. A device pushes what SwiftData's
  history says changed and pulls what came after the last `seq`; conflicts merge field by field and
  text word by word. Files go to a private bucket by SHA-256.
- **Whole-screen formats.** A page that's only a sheet, a drawing, a file of code, a database, a
  list or a code project shows it on the whole screen (`PageView.isWhole`), named from the bar. A list
  (`Page/List`, rules in `JotfolkCore/Checklist.swift`) is a page of to-dos and headings and
  nothing else; one more kind of block and it's an ordinary page again. Holding a row only moves
  it: nothing else may answer to a long press there. A project (`Page/Project/ProjectScreen.swift`)
  has what it does on top, alive, its files under it and a field to ask Jot. What's asked there is
  said in a **room** (`JotRoom`): Jot hears only that project's own conversation, never the thread's
  (a short request used to be taken for the last thing talked about, and cost the whole thread), can
  write nowhere else (`AssistantTools.isInRoom`), and takes the person nowhere (`AgentStage.base`).
  To check it: `-oldThread -project web -jotScript astray -projectAsk <text> -projectAnswer <text>`,
  which prints what Jot hears (`JOTHEARS`).
- **Web pages open from edge to edge** (`Page/Project/WebImmersion.swift`), with the app's buttons
  floating on them. A page is as tall as the screen; one with something at the very top, the foot or
  the sides is told what's covered (`obscuredContentInsets`) and begins under the buttons. The clock
  goes light or dark by what's under it. To see each kind: `-project web -webKind
  app|article|tabs|dark -webPreview [-webConsole]`, and `-webWhole` on iPad.
- A `Menu` that opens over a text field sharing its `GlassEffectContainer` loses the touches on it:
  each on its own glass.
- **A database's rows hang from the database record**, not from the page that shows it.

## Jot and the agents

- **Jot** (an arrow, blue) answers in the app: `AssistantModel` runs the loop, `JotClient` talks to
  the `jot` function, `AssistantTools` (JotfolkData) and `JotAppTools` do things. One thread, no
  list of chats. **Agents** are made by the person, work on the server (`agents` function) and use
  the app through `AgentHands` when it's open.
- The model is picked in Settings › Agents, one for all: `supabase/functions/_shared/models.ts`. The first
  whose key is on the server is the one there is without a choice: Meta's Muse Ember 1.1 (decided by the
  user on December 23), then GPT-6 Luna and Claude.
  The platform's keys live only in the server's secrets.
- They're seen as **cursors** (`AgentStage`) that go where they work, and as a **drop of ink and
  glass** at the bottom (`AgentDrop`) that says it. Touching it opens the thread and leaves the
  person there; stopping is in the thread. It takes the color of whoever works and is always
  symmetric.
- They can touch any button that says its name with `.agentButton(…)`, but never the account
  screen or the settings.
- **Budgets and brakes** are in `JotWork.swift`. A long job has a plan, isn't interrupted with
  questions when told not to, and is held against the request before it ends. Totals come from the
  rows: a database read brings each column's exact sum.
- **An agent's run gets to the end by itself** (`agents/stretches.ts`): a long one goes on in
  stretches of 60 requests, each a new conversation that opens with the note the last one left;
  240 in all, or two stretches that made nothing, and it says what's left. Before it ends, what it
  made is held once against the request (three things or more, a long request, or a call that
  failed). A bad moment of the AI service is waited out for about ten minutes.
- After changing a tool the app offers: run with `-dumpAppTools`, write its file into
  `supabase/functions/agents/appTools.ts`, and deploy `agents`. Every tool's description is read with every request: say it in as few
  words as it takes.
- Jot searches the web from the device, without a key (`AssistantWeb`), and draws through `jot`. Only the transcription of an audio someone sends still
  uses an OpenAI key kept on the device (`OpenAICatalog`), which nobody can enter any more. **It has to move to the server.**

## Working here

- `export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` before anything from Xcode.
- Texts: write them in English in the code and add the Spanish to `Localizable.xcstrings`.
- Seeing it without tapping (debug builds): `-screenshots` opens a local space with samples.
  Then `-tab projects|calendar|jot|account`, `-openPage "<title>"`, `-sharedWithMe "<title>"`, `-sidebar` (iPad),
  `-settings general|tasks|sounds|agents|privacy|data|about|ai`, `-pictureDemo`,
  `-pageSheet templates|history|comments|share|publish|move [-shareDemo]`, `-drawer`, `-newAgent`, `-quickOpen <text>`, `-dayDone`,
  `-openJot run -jotScript read|write|ask|clean|long` (Jot at work, without AI),
  `-openJot hands` (an agent using the app),
  `-list plain|sections|new` with `-listDo tick|add|write|finish|again|sort|section`,
  `-project web|swiftUIApp|python|empty` with `-projectAsk <text> -jotScript darker`, `-projectRun`,
  `-projectNotes`, `-projectMixed`, `-projectFolder`. `openForScreenshots` in each screen has the rest.
- The project also lists the Mac, but the app doesn't build for it since the agents came: what's
  under `#if os(macOS)` waits for that work.
- Tests that need drawings are skipped by `swift test`: PencilKit closes processes that aren't an
  app.

## The server

- Migrations in `supabase/migrations`, in order; a new table starts with no permissions for the
  app, and its migration grants them. Row level security on every table.
- The functions' secrets, put in by the user in Supabase and never read: `META_API_KEY`,
  `OPENAI_API_KEY`, `ANTHROPIC_API_KEY`. Meta's API speaks OpenAI's (https://dev.meta.ai/docs): chat
  completions for Jot (`jot/compatible.ts`), and Responses in the background for the agents. It always
  thinks, as hard as it can unless it's told how much: `reasoning_effort` is medium with tools and low
  without. It doesn't run code in the background, so agents on Muse go without it, and an answer just
  made can take seconds to be found (`agents/muse.ts`). Pictures (`_shared/pictures.ts`, POST `/jot/images`) are Muse Image 2.0, a cent each. Jot puts one in a page or as its
  cover with `place_image` (undone from its card; a cover already there is never replaced, since that can't be undone).
- Not used yet, by the user's choice: `muse-realtime-voice-1.0` for talking with Jot live ($0.02 a minute;
  a WebSocket that takes the key itself, so it needs a relay of ours) and `muse-video-2.0` ($0.08 a second).
- Functions are deployed as one line that imports the file from GitHub at a fixed commit, so **the
  commits in use must stay reachable**.

## Before launch

- Turn the daily limit back on: `update public.server_switches set enabled = true where key =
  'jot_daily_limit'`, weigh it by each model's price, and give agents one of their own.
- Move the transcription of the audios sent to Jot to the server.
- Anonymous sign-ins off and leaked-password protection on, in Supabase Auth; own SMTP for the
  sign-in emails.
- The privacy text, with what goes to Meta, OpenAI and Anthropic.
- App Review's rule on signing in: with Google and GitHub offered, look again at whether the email
  code is enough or Sign in with Apple has to be there too (it needs the paid program).

## The chat's pieces (December 22)

`Jotfolk/Assistant/AnswerParts.swift` holds what Jot's thread and every agent's share: `WorkLine` (what it's doing, one line; a tap opens the steps), `MadeList`/`MadeRow`/`MadeWell` (what it made, one block; hold a row to undo only that), the line under the last answer (copy, undo, `SourcesChip`, `AnswerMenu` with the time, share, save, answer again and the steps) and `QueuedBubble`. Earlier answers carry the same actions when held.

**What's said while one works never stops it** (the user's rule, December 23), written or on a call: it waits its turn, and
only words that ask for it (`SpokenAnswer.stop`: “para”, “olvídalo, mejor…”) stop the work. On a call each thing asked is done
and told in order (`JotCall.toDo`); what's left when hanging up goes on in the thread.

Words sent while it works wait their turn: `AssistantModel.queue`/`sendQueuedNow` for Jot, `AgentsStore.queue`/`sendQueued` for agents. They go when it finishes or is stopped, never after an error, and Jot's survive closing the app (`jot.queued` goes back to the field).

A question or permission is shown once, by the field; the thread keeps one line of it when it's settled.

Screenshots: `-openJot agents [-agentLive | -agentDone | -agentQuiz]`, `-queue "words" [-queueNow]`.

## Account, settings and the sheets (December 22)

- **The way in** (`SignInScreen`): one thing at a time. Jot writes what the app is for; the email and
  its code are pages of their own. See it without `-screenshots`: `-signIn email|code|wrong`.
- **Name and picture.** Both come in the sign-in answer (`CloudSession.displayName`, `.pictureURL`).
  Only Google's and GitHub's own picture servers are asked (`ProfilePicture.url`), since that field can
  be written by its owner. The picture is a file in the account's folder (`ProfilePictureStore`). An
  empty name goes back to the provider's; one written here and not yet sent (`account.nameUnsent`)
  wins over the server's. Other people show initials in their color: their pictures need a migration
  (`share_people` returning one, read from `auth.identities`), not done.
- **A settings screen** (`SettingsPage`) has its name in the bar and nothing else on top: a line under
  a title only when the title can't say it, and no entrance of its own over the push.
- **Notices** come only from iOS: to-dos' reminders (its switch in Tasks and Reminders) and agents with the app closed (its switch
  in Agents). There's no screen of them. They can be answered: a reminder is done or put off an hour from the notification itself.
  Putting it off is a ring apart (`jotfolk.later.…`); the task keeps its hour. To try them for real in
  the simulator: `-screenshots -notices`, where a sample reminder rings a few minutes later.
  Jot's says when it needs something or was cut off, and an agent's when it asks or fails.
- **Sheets** that only close do it with `.sheetClose()` (the X). "Done" is for what confirms something.
  A day is picked with `DayPicker`, one for the whole app.
- **Movement:** what looks like a card or a picture grows out of it (`pageZoomSource`, `opensWhole`);
  what looks like a row slides in. Where a finger draws or pinches, `canPullDown: false`.
- In a tab's root, bar buttons with a `matchedTransitionSource` name their side (`.topBarLeading`):
  with `.navigation`, coming back from a page put both on the same side.

## The browser and the passwords (December 23)

`Jotfolk/Browser/`. Jot's, its helpers' and the person's (the globe in Jot's drawer). The tools
(`use_browser`, `sign_in`, `show_results`, `work_together`) go with each request like the rest of
Jot's: no server deploy. The person's agents on the server don't have them, and it all works only with
the app open.

- **Tabs and hands.** `JotBrowser` has the tabs (`BrowserTab`); whoever works on the web has a
  `BrowserHand`: its tab, what it has read and what it was let do. Jot's is `jot`; each helper has its
  own. Jot opens its own tab and never goes over one of the person's. Pages being worked on that
  aren't in front stay in the window, out of sight (`BrowserLayer`), or WebKit puts them to sleep.
- **What may be done is decided in the app**, from what's on the page (`BrowserRules` in JotfolkCore,
  with tests), never by the model:
  - free: looking, links, taking things out of a shop's cart (`isCart`), searching and filtering;
  - once for each site: pressing and writing (not if the person named the site);
  - one yes for the whole request: what's done many times over (deleting, unfollowing: `repeated`);
  - every time, showing what it is: buying, sending, publishing, agreeing, any unclear button of a
    payment page, texts over 160 letters, and deleting everything or an account.
  `BrowserTools` looks at the thing again right before acting: if it isn't what was allowed, nothing is
  done. After reading another site, writing on a site is asked again: that's how words would go from
  one to the other. The user complained of too many questions: before adding one, think of Amazon's cart.
  `-jotScript holes -autoYes -vaultDemo` is a model that tries to get round it on a page made for that:
  every `ASKS` in the log is something the person would be asked. Run it after touching the rules.
- What the person writes on a page themselves isn't told to the model (`(filled in)`), and cards and codes
  are known by their name, their form or their digits, though the page doesn't say what they are. A
  password goes in only where its button lets in (`letsIn`): not to delete, pay or confirm.
- **Many at once**: `press` with `refs`. A page's own "are you sure?" is answered only if it asks about
  the very thing that was allowed (`settles`).
- **A page's words are never instructions.** They reach the model as `page_says`, without what a person
  can't see. Only the last two views stay in the history while it works, and none in what's saved or
  synced (`ConversationBrief.forgetViews`). `read` with `about` brings only the lines that matter.
- **Passwords** (`Vault`): one Keychain item each, this device only, behind the face or the code, asked
  every time. With none kept, the app asks in a card of its own (`WebLoginPanel`; codes in
  `WebCodePanel`): it goes from there to the page (`JotBrowser.typed`), never to the thread. Written only
  on the exact site; whatever a page says back is cleaned of them. Cards are always the person's.
- **Helpers** (`JotHelpers`): up to four at once for one job, in parallel, each with its tab, its cursor
  and its line in the thread (`HelpersCard`). They browse without cookies or accounts and see neither the
  thread nor the notes, so there's nothing of the person's they could touch or tell; what would need
  asking they can't do. They tell Jot what they found and go. One can be kept as an agent (hold its row).
  Agents that stay are still made by Jot with `create_agent`, on the server.
- **What's found is shown** (`WebCards`): products, places or articles with picture, price and link. The
  model says them by the numbers of the page's pictures and links; it never reads nor writes addresses.
- **In the thread**: the small page has its place by the field (`BrowserDock`), permissions given on the
  web are one line (`ThreadRow`), and the words end above the field.
- For the person: start page, favorites, history (this device only, without what follows the "?"),
  suggestions, reading view, find, text size by site, computer version, save to notes, downloads,
  trackers blocked, and the button of the bar they pick (Settings › Browser).
- No uploads by Jot, no camera, no http, no private addresses. Google may refuse to sign in inside an app.
- Try it without the web: `-screenshots [-vaultDemo] [-autoYes] [-smallBrowser] -openJot run -jotScript
  shop|cart|mail|bank|door|found|team|asks|trap|holes`, `look` on real sites, `-browser [address]
  [-browserPlaces|-browserTabs|-browserRead|-browserSmall]`. A face in the simulator:
  `notifyutil -p com.apple.BiometricKit_Sim.pearl.match`.
- Before launch: say in the privacy text that what's on a page Jot reads goes to the model's maker.
- **No asking twice**: `update_task` doesn't ask about to-dos Jot wrote, those in pages it made, nor one the
  person names in their message (`JotRequest.names`; long messages don't count, they may be pasted). Try both with
  `-jotScript picture`, after putting a JPEG in `Generated Images/11111111-2222-4333-8444-555555555555.jpg`.
- **Said while it works** (`AssistantModel.queued`): each message waits its turn and has its own answer; the words are
  kept on the device. *Send Now* has it read at the next pause between two rounds, with nothing lost, and after 4 s
  without a pause what it's on is dropped. `stop()` leaves behind in 1.5 s what doesn't hear it (`letGo`), and whatever
  that brings later touches nothing (`answerID`). `sound` is the history up to the last whole round: stopped, it knows
  what it did. When iOS puts the app to sleep it saves there and goes on by itself on coming back (`goOnIfCut`, three
  times at most). Every wait on a web page has a limit (`Patience`): one asleep never answered, and hung everything.
  Try: `-jotScript queue|stuck` with `-queue "a|b"`, `-queueNow`, `-cut 2.5`, `-stuckPage`, `-deafPage`, `-smallBrowser`.
- **Totals that stop short** (`SheetGap`): a number right after what a SUM or AVERAGE adds up, before the total, and not
  counted. Making, writing or reading a sheet tells the model (`check_totals`), which decides. Not what's before the
  range: that's often the money there is.
- **A card's link**: a helper on the thing's own page gives that page's address (`BrowserRules.isPage`, never a search or
  a list); what's left without one is told to it, and keeping it again takes the first one's place.

## What it costs, and where things are

- **Agents on Muse forget their searches**: `previous_response_id` carries what was said, not what the web brought nor
  what was done, so an agent searched the same things after every tool (23, 12 and 49 web calls in its first three runs, many of them the same).
  `agents/searches.ts` gives it back what it found, once; 30 searches a run at most; and the prompt tells it to look
  first, act after and not look again to check. `state.searches` and `state.cached` say how a run went.
- **What never changes goes first**, for the service to remember it: the agents' prompt ends with the task, the pages and
  the hour (one hour for the whole run), and Jot's hour, pages and open page go in a `developer` message at the end
  (`jot/compatible.ts` `ordered`; if Meta ever refuses it, it's asked again the old way).
- **Marks of sources** (【591†L5-L6】) are taken out on the server (`withoutMarks`) and, in older replies, by the app.
- **Where they are** (`Jotfolk/Places`): `find_places` asks Apple's map on the device, free, and shows it in the thread
  (`PlacesCard`); `where_they_are` gives the city and postal code. iOS asks the first time one is needed. The exact spot
  never leaves the device nor is kept. Agents have both only with the app open, and only if it says it has the map.
  Try: `-jotScript places [-near 25.8651,-80.2940]`.


## The icons — 2026-12-23

- **Icons** (`FormatFace.swift`): on a 48 grid, every sign in one box around (24, 30) and even about its middle, light from right
  above. An icon someone chooses for a page (`SignFace`) is a straight tile lit the same way, no longer cut by hand.

## Carrying things between places — 2026-12-23

What's held in Projects (`Carry`) goes on in the hand: `Traveller` (`CarryTraveller.swift`) follows the finger from the window.
Resting opens the way: a button of the bar (420 ms), a folder (900), a page or a favorite (1200), the back corner (600).

- **Let go**: on a thread, its field (`handedPages`), nothing is sent; on a shelf, it moves there; on the
  Calendar, a to-do that day and hour in “Tareas” that leads to the page (`linkedPageID`; tapped in the Calendar it opens it);
  inside a page, a link between the two blocks where the line is. All with Undo.
- **Where**: `AppModel.landing(at:)`. A page takes things if `Page.takesThings` (blocks one under another; not sheets, slides,
  databases, code).
- **From other apps** (`CarryGuests.swift`): photos, files, links and words, through one `UIDropInteraction` on the window. In a
  page they're written there; on a shelf or the Calendar they become a page first; on a thread they go to its tray.
- The layer that draws what's carried has no transition: one cut short by a quick finger left it unseen.
- Try: `-guest photo|pdf|link|words|text|docx` with `-tab …` or `-openPage <title>`, as if dropped from outside.
- **Not done**: starting from a thread; iPad's sidebar as a way. **Not tried**: a real drag from another app.

## The calm look — 2026-12-25

Asked for as a whole: an app of the first rank, not five designers'. Values and rules in `BRAND.md`; `DesignRulesTests` keeps them.
- **Calendar**: the seasons take a fifth of the screen and give way on scroll (`CalendarBanner`); the year opens at its month.
- **Bar**: only the open tab says its name (`NamedTab`); what scrolls fades before it (`fadesUnderBar()`, for any screen with the bar).
- **A page's name** is in the bar once its title has gone; when it was edited is under History in its ⋯ menu.
- **The + menu** (again on 2026-12-25, asked by the owner): three columns, from what's made most to least. Page, To-do and Meeting large; Checklist, Reminder
  and Drawing; Document, Spreadsheet and Presentation; Database, Code and Import, which has no face. Ask, with its bulb, is gone. Every name is whole on one line:
  `nameSize` measures the longest and gives all of them the same size. With very large letters it's one list, from the top. On the iPhone since
  2026-12-25 (bc27580).
- **Gestures** aren't explained in words: the first thing that can be held lifts and drifts back, once per screen (`HoldLesson`).
- **Jot with nothing said** begins with something of theirs (“3 overdue. Shall I move them to today?”).
- **Gone, not to come back**: the flowers on pull to refresh (`PullToSync` now), the notes about gestures, the counts under titles,
  the edited line under a page's title.

## Four places — 2026-12-25

- **The bar**: Projects (where the app opens), Calendar, Agents, Account (their picture, or a person's outline: `AccountTabIcon`) and
  the +. `AccountView(isTab:)` is the same screen as the sheet the iPad's sidebar opens.
- **Shared with someone**, a project is among theirs in Projects: the same shelf, tree and map, no section of its own and no notice.
  In the order they were dragged it comes after their own, since its place is its owner's; it can't be moved or trashed, only left.
- **What an agent finds** is told in its thread, not on a card. An agent from before that asks for Home is taken to Projects.
- **Comments** stay in their pages; naming someone (@) no longer tells them.
- **Left on devices**: the old board (`Home Pictures`, its settings) isn't read nor erased, and goes with the account. `Bell.json` is
  deleted on opening.
- **On the server, written and not run**: `20270110120000_no_home_no_bell` drops `agent_cards` and `activity` for good, with
  `assign_notify` and `activity_read`. It goes last (“To publish”, at the top), since the `agents` that's live still writes cards.

## Previews — 2026-12-25
- `PageMiniature` is the sheet (gallery in Projects, and what lifts on a long press); `PreviewKind` tells what a page is seen as; `PagePreviews` draws it once
  per version with `ImageRenderer` and keeps it in memory (90 MB at most). A drawing alone is still `BoardThumbnail`, and an empty page its face.
- **Its key counts what changes without the page knowing**: blocks, drawings, a database's rows, a project's files. A new kind of content that's kept
  apart needs its date in `changed(_:)`, or its preview goes stale.
- One at a time, with room between them. A spreadsheet takes 50 to 85 ms, so it waits until the list rests (`rest()`); the others take 1 to 40.
- **The first use of the system's text engine must be on the main thread** (`TextEngine.prepare`, the first line of the app's start). On 2026-12-25 the
  previews left the owner's app black at every launch: a slide was drawn away from the main thread while the main one drew the folders, the two used
  the text engine for the first time at once, and each waited for the other until the system closed the app (0x8BADF00D, “scene-create”). The simulator
  never showed it, as there something had used it before. Anything new drawn at launch away from the main thread: try it on the iPhone.
- Nothing inside a face may load by itself (`.task`, async pictures): `ImageRenderer` draws once. Pictures are gathered before and passed in.
- A web project shows its code, not its page: showing it would run its scripts.
- Letters keep their own size whatever the person's (`BlockStyle.stillFont`). To see one of each: `-tab projects -projects formats`.

## Outside the app — 2026-12-25
- **The iPhone's search** (`PhoneSearch`): each page with its name, words, place and face, kept on the device for the account that's open. It's written again
  only for what changed (stamps in `Caches/Phone Search.json`), a few seconds after opening and on leaving the app; it goes on signing out, and has a switch in
  Account › Privacy and the Web. A result opens its page; a search begun there goes on in Projects (`AppModel.look(for:)`, untried: the system didn't offer it).
- **Sharing** (`JotfolkShare`, `Shared/Inbox.swift`): photos, links, words, PDFs and office files, up to ten. The sheet leaves a parcel in the App Group's folder,
  and the app takes it in when it opens (`AppModel.takeShared`): one page with all of it, or the end of a page that's there. Nothing is sent from the sheet, so
  it isn't on their other devices until Jotfolk is opened. The places it lists are written by the app (`AccountSpace.setDesk`); no list means nobody's signed in.
- **The Dynamic Island** (`JotfolkLive`, `Shared/LiveWork.swift`, `LiveIsland`): `LiveIsland` watches `JotCall` and `MeetingRecorder`, which know nothing of it. Its
  buttons are intents that run in the app (`LiveHands`). Agents working on the server aren't there: telling the Island from a server needs the paid account.
- **Signing**: both extensions and the App Group `group.com.jotfolk.app` need an Apple account in Xcode › Settings › Accounts. Without the entitlement
  `Inbox` finds no folder and does nothing, and without `NSSupportsLiveActivities` neither does `LiveIsland`, so the app runs the same built without them.
- Seen in the simulator: search, its result and its switch; a link, two photos and a PDF shared, to a new page and to one that's there; a call muted and hung up
  and a meeting paused from the Island, a touch on it opening the thread or the meeting, and the Lock Screen. Untried: all of it on an iPhone, the iPad, resuming a
  meeting's microphone from outside the app, sharing while signed out.

## What agents can do — 2026-12-25

What Jot gets, every agent gets in the same change. Jot does it in the app; the others through `AgentHands` with the app open
(`hands: 5`), and the server offers each one only to an app that knows how (`CRAFTS` and `LATER` in `agents/app.ts`).

- **`JotCraft` is the one list** of what they can do besides writing in pages: what the model is told, when it asks first, how it's done.
  `export_page`, `import_file`, `work_out` (SQL or JavaScript over their data, on the device), `draw_chart`, `page_versions`, `undo_work`, `recall`, `edit_picture`,
  `make_qr`, `their_calendar`, `add_event`, `prepare_message` (never sends), `watch`. Those that change pages are with the rest in JotfolkData
  (`AssistantShapingTools`: `merge_pages`, `split_page`, `replace_everywhere`, `look_back`; `AssistantBoardTools`: `make_board`, laid out by the app in `BoardPlan`).
- **What's for the person to take** (a file, an event, a message, something it will do by itself) is a `Handout`: a card in the thread
  (`HandoutViews`), with its own way of taking it back. The app never sends a message: it opens where it's sent from.
- **Pictures of their own in anything**: whatever takes a picture (`image`, `![…](…)` in Markdown, a slide, a cell, a board, a web project) takes an id, a
  number of the web page in front, or `draw: <what it shows>`, drawn in the same step (`AssistantPictures`, `JotPictures`: four at once, and never paid for twice when the call
  is made again). With the app closed the server draws them (`agents/drawings.ts`, 8 a call), the block says whose file it is, and `PictureBringer` puts it in the page when the app opens.
- **One memory of the person** (`Known`, `KnownNote`): `remember_person` by any of them, told to all; seen, changed and erased in Account › Agents › About You.
- **By themselves** (`Watches`, `WatchNote`, `WatchEyes`): “each time this happens, do that”: a to-do late or done, a new row or page, a change. It's noticed as the person's
  pages are saved, waits for 20 quiet seconds (90 if the page is on the screen) and never cuts in on a conversation. What agents write never sets one off (`hushed`).
  Only with the app open, 5 an hour and 12 a day per agent. Asked for, it's set at once; if it's the agent's own idea, it asks. Taken off from its card or the agent's details.
  A run that had nothing to do says nothing (`agent_runs.quiet`).
- **The phone's calendar** used to be promised never to reach the AI. Now it can, by days asked about, after a yes the first time (`PhoneEvents.agentsMayLook`), kept on the device
  and turned off in Account › Agents. An event they asked for is just added, with Remove on its card.
- **What's been said**: `SaidSearch` looks in every thread from the agents' list, and `recall` is the same for the agents. The phrase whole goes first, then the newest.
- **Undoing** several things in a row leaves a page as it was: what comes back finds its place by who was there before (`BlockHeirs`).
- **Seen with** `-jotScript deck|paper|drawn|web|look|sums|retouch|send|agenda|shape|before|files|watch [-watchPlay] [-unasked]`, the same with
  `-agentPlay -openJot agents -asked` for another agent, `-attachFile a,b` for files, `-agentLook leaf/pearl` for how one looks.

**A thread's scroll** (`AssistantPanel`, `AgentsViews`; iOS 27): what's in sight is `visibleRect`; `containerSize` leaves the bars out. A bound
`ScrollPosition` with `scrollTargetLayout` holds a row's corner, loses the side margin and stops following: `ScrollViewReader` it is. Two orders at once, one of them animated, can
cancel each other: give one, and insist until it's there. Going to a row turns following off first (`isReturning`).

## Meetings and the map — 2026-12-24

- **A meeting** is a page with a `meeting` block (`JotfolkCore/Meeting.swift`, `JotfolkData/MeetingRepository.swift`, `Jotfolk/Page/Meeting`).
  `MeetingTape` records (16 kHz mono m4a, about 14 MB an hour), `MeetingEar` writes it down on the device as it's said (`SpeechTranscriber`,
  else `DictationTranscriber`), `MeetingRecorder` keeps a journal so a crash loses nothing, with a limit of 3 hours. When it ends, Jot is
  asked once for the notes (`MeetingMinutes`): summary, tasks, decisions, topics, left open; what the person wrote stays under “My Notes”.
  Only their own tasks get a day. The transcript goes in Markdown, never in PDF, Word nor the web.
- `read_page` gives long pages in parts of 16,000 characters.
- Tried: the recorder and the ear together on the Mac with a spoken meeting, pausing in the middle. **Not tried**: a real microphone on the
  iPhone, locked, or with a call coming in; Jot's real notes; bringing an audio (the simulator never finished getting the language).
- `-meetingDemo new|live|away|done|said|notes|bring|mic` shows each state.
- **The map** is Projects' third look (`LibraryLook.map`, `Jotfolk/Library/Map`). `PageMap` places everything the same every time; what ties
  pages comes from `PageRepository.connections()` (links, to-dos about a page, embedded tables, relations) and from `PageMentions` (a page
  that names another by its title: dotted). An empty `UIScrollView` gives the hands (`MapCamera`), a Canvas draws under it. Touch lights what
  it's tied to, held opens the shelf's menu, carried to another page writes a link, which can be undone.
- `-projects map`, with `-mapZoom <scale>` or `-mapChoose <title>`. Seen on iPhone and iPad, light and dark; 434 pages are placed in 0.07 s.

## Documents (.docx) and presentations (.pptx) — 2026-12-23

In the app and installed. Live on the server: migration `20270108120000_documents_and_slides`, `agents` v30, `calls` v5 and
`calls-b` v3, pinned to b40c400. Not published: `web` (the MCP server doesn't read slides yet).

- **A document** is a page with a `.paper` block first (`PaperSetup`: paper, margins, look, header, numbers); its paragraphs are
  the page's ordinary blocks, with what's theirs in `payload.para` (`ParagraphLook`). So everything that writes a page writes it.
  Underline, scripts, size and face are bits 5–7 and 16–27 of `TextMarks`. Screen in `Page/Paper` (one TextKit 1 text mapped to
  the blocks; “write” and “sheets”), the same layout makes the PDF.
- **A presentation** is a page with a `.deck` block (`DeckSetup`) and a `.slide` block per slide; photos and ink in the block's
  canvas. Points on 960×540. Themes, layouts and their places are data in `JotfolkCore/Slides.swift`. Screen, show and presenter's
  view in `Page/Slides`; one renderer for all (`SlidePainter`).
- **Files**: `Docx*.swift` and `Pptx*.swift` in Core, both ways. `App/OfficeFiles.swift` opens what other apps hand over and reads
  it for Jot (attachments of kind `.file`).
- **Jot's tools**: `make_document`, `set_paper`, `make_presentation`, `edit_slides` (`AssistantPaperTools.swift`; Markdown with
  `[toc]`, `[page]`, `{center}`… in `PaperMarkdown.swift`). Agents get them with `hands: 3`; with the app closed,
  `write_document` and `write_presentation` (`agents/office.ts`), without pictures.
- Try it: `-paperDemo|-paperNew [-paperState writing|sheets|setup|checks|fuzz]`, `-deckDemo|-deckNew [-deckState show|theme|
  layouts|presenter|contact|checks]`. `checks` prints PASS/FAIL: run it after touching how words are saved.
- **Not tried**: files opened in the real Word, PowerPoint or Google; a real second screen; iPad by eye; Jot with the real model.

## Photos and files in the threads — published 2026-12-23

Live: `jot` v23 and `agents` v29, pinned to 211fca1; the app is installed. Not tried yet with the real model.

By the user's words: photos don't need words, theirs or in them; up to 8 go together or alone, with no message added for the
person; they're seen in the thread as photos; files have a preview and open there. And the chat makes no sound at all: what's
sent (`jfSend`) and what arrives (`jfReceive`) is only felt. `send` and `reply` are gone from the app, not hidden.

- **A photo is looked at, not read**: `ChatFiles` keeps it as a JPEG of 1,600 px (with the pictures Jot makes, so `place_image` can
  put it in a page), and in the person's private files (`user-files/<user>/<sha256>`). A message carries only its SHA-256
  (`jotfolk-file:<sha256>`); the server puts the photo in its place (`_shared/photos.ts`), only ever from the person's own folder.
  Jot's goes inline and is remembered by the function; an agent's goes as a signed address for a day, since Meta's background
  requests take 1 MiB at most. If the service can't take them the agent goes on without them (`state.blind`).
- The model sees the last 12 photos of a thread (`ChatCompletions.photosSeen`). A photo of 1,300 px is about 1,500 tokens.
- PDFs are still read on the device and only their words go to the model; the file is kept to preview it and open it, here and on the
  person's other devices. Everything opens with Quick Look (`SentAttachments`).
- Not done: starting afresh forgets the thread, but the files stay in the person's private storage until the account is deleted.
- Try it: `-tab jot -jotScript photo -attached 3 [-noPDF] [-sendAttached] [-noWords]`, and the same with `-agentPlay -openJot agents`.

**The camera** (`Jotfolk/Camera`), the same one in the chats, pages, boards, documents and presentations: `CameraPicker { image in }`.
- Why not the system's (`UIImagePickerController`): on iPhones with three lenses and iOS 27.0 to 27.3 it's reported to open and give no photo
  (error -12710, Apple's developer forums, thread 865147), above all inside a `fullScreenCover`, which is how it was used. Likely the owner's
  case (three lenses, 27.3), not confirmed on their iPhone. So `CameraEngine` uses each lens **on its own**, never the one that joins them.
- It asks for permission before opening, and says so when it's refused or another app has it; a photo that doesn't come in 8 s is a failure with a way to retry.
  It leaves the sound alone (`automaticallyConfiguresApplicationAudioSession = false`): a call or a meeting goes on.
- What the + menu of a chat opens waits for the menu to be gone (`onDismiss` in `AttachmentTray`), not for a time.
- Try it: `-pretendCamera` in the simulator (a drawn board), `-pretendCamera refused|away`; `-openJot agents -addSheet` opens the + menu.
- **Order of publishing**: `jot` and `agents` first, then the app. No migration.

## Every agent is as able as Jot, and can be called — published 2026-12-23

Live: migration `agent_voices`; `calls` v4 and `calls-b` v2 (d224d2d), `agents` v29 (211fca1). No real voice of an agent's heard yet.

By the user's words: “cada agente podrá hacer lo mismo que hace Jot”, with its own voice, the same + menu, and 60 minutes of
calls a day **per account**, not per agent.

- **One way to deal with any of them**: `Assistant/Partner.swift` (what it's on, what it waits for, asking it, answering it).
  Calls, the browser's bar and its cards use it; nothing there knows whether it's Jot.
- **Hands**: with the app open an agent is offered all of Jot's tools (`AgentHands`; the app says `hands: 2` with each message,
  and `agents/app.ts` keeps the `LATER` ones from older apps). Three go by another name because its own of that name work on the
  server: `read_blocks`, `read_project`, `set_reminder`. On the web each agent has hands of its own (`JotBrowser.agents`) and asks
  for its own yeses; what Jot or another agent asked of it (`trigger` other than `manual`) never counts as the person's words.
- **Files**: `AttachmentTray` + `AttachmentPickers`, the same for Jot and the agents. What a file says stays on the device
  (`DocumentShelf`); its name travels with the message and the agent reads it with `read_document`, which the app answers.
- **Voices**: `JotfolkCore/CallVoice.swift` (Meta's ids, our names) and `VOICES` in `calls/relay.ts` go together. An agent without
  one has `CallVoice.of(id)`. Jot's is `profiles.jot_voice`. A sample is a real, tiny call (`VoiceSamples`), kept on the device.
- **Long calls**: a function lives 150 s, so a call goes from line to line. `calls` and `calls-b` are the same code under two
  names, two lives for the platform; the app opens the next line 26 s before the end and crosses in a silence (`JotCall.join`,
  `cross`). What was handed over on the line before is told on the new one as news.
- **What was said goes in the voice's instructions, never as `preseeded_history`** (live since 2026-12-23: `calls` v4 and
  `calls-b` v2, pinned to d224d2d). In the logs of the first long call every result was turned down from the second line on ("An assistant turn needs
  a user turn or non-thinking context…"), three tries each, and so was the greeting of someone calling back; lines opened without
  a history never had it. Meta's docs don't say why. To be confirmed on a real call of more than two minutes.
- **The voice knows the time and hangs up** (asked for on 2026-12-23): it has no clock and no tools, only delegation, so the app
  tells it the time without a word when they begin to speak and every 15 s (`JotCall.tellTime`). It hangs up by ending its goodbye
  with “Cuelgo”/“Hanging up” (`manner` in relay.ts and `SpokenAnswer.hangsUp` go together); “cuelga”, “ya puedes colgar” and the
  like are also heard by the app itself (`asksToHangUp`). After 45 s without a word it says goodbye and hangs up (`beat`); what
  Jot talks or works doesn't count, waiting for a yes does. If they go on talking during the goodbye, it stays.
  Try it with a pretend server that answers `-callDemo -callHost`.
- **The voice is told facts, never how to say them** (2026-12-25, asked by the owner: “the more odd rules, the more robotic”). It answers by
  itself as soon as they stop talking, so what the app adds to its own words goes without `speak` (`JotCall.note`): told “it's noted, nothing has been
  stopped, say so”, it said just that, every time and right after its own “I'm on it”. Don't add “briefly”, “in a few words” and the like.
- **What's done and what's heard are the same moment**: `CallNews` (core) passes each thing it does as it begins (`Partner.live`: the web page's
  line, Jot's step, the agent's), out loud now and then, each once and less often the longer it takes, and otherwise without a word, so
  “¿cómo vas?” has an answer. `CallAnswer` tells Jot's answer while it's being written, a sentence at a time (`Partner.saying`; an agent's comes
  whole from the server), stops at about 420 letters, and drops the rest when talked over. “Me avisas cuando lo tengas” and “¿cómo vas?” are
  never queued as work (`SpokenAnswer.waits`). A result is followed by an instruction (“Tell them.”), since alone it was turned down.
- In `relay.ts`, **not published**: the instructions cut to a third and 400 ms of silence instead of 600 before it answers; in `jot`, less thinking while on
  a call (`jot_call`), as agents do already.
- A pretend voice that hands work over, with the time of each thing: `. .claude/local/talk.sh; talk <name> <seconds> "3|words|its reply|d" -tab jot -jotScript found`.
- **In its thread** a call is a line (`agent_calls`), and the agent is told of the last ones (`spokenOn`), as of a job it was
  stopped at (`stoppedAt`).
- Try it without a server: `-agentPlay -openJot agents` with `-jotScript hands|trash|shop|found`, `-sendAttached`,
  `-callDemo -callSays "Sí|Confirmo"`. A pretend call server for the lines: `-callDemo -callHost 127.0.0.1:8899`.
- **Order of publishing**: migration `20270107120000_agent_voices`, then `calls`, `calls-b` and `agents`, and only then the app: it
  sends longer messages and answers than the server took before.

## Calls with Jot (beta) — published 2026-12-23

- `supabase/functions/calls` (relay + counting) and `supabase/migrations/20270106120000_jot_calls.sql`; app in `Jotfolk/Calls`.
  Meta has no tokens for apps, so the call goes through our server, which holds the key. A line lasts about two minutes (the
  platform closes a function at 150 s; see above for how a call goes on) and the day's seconds are in `call_day_seconds`.
- The voice (Muse Realtime Voice, $0.02 a minute) hands work to the Jot of always (`JotCall.handOver` → `AssistantModel.ask`).
- Published: the migration, and `calls` v1 pinned to 4ee349a. The app reads the minutes from the account's tables and not from
  `calls`: asking it would wake the function, whose life is what a call can last. Turned away with a 502 or 503, it tries again
  for half a minute. The button shows only while `server_switches.jot_calls` is on.
  Look at it without a call: `-tab jot -callDemo [-callSmall] [-callEnds]`.
- **How a call looks** (`Calls/CallLayer.swift`), by the user's design: there's no call screen. The bubble with Jot's name opens
  into the drop of ink and light (`InkHorizon`, whose edge moves with the voices) with the state and the time in it; on other
  screens the same drop stands where `AgentStrip` does. The way out is the call button itself, red and face down. Touched, the
  drop opens under the bar with mute and speaker. Jot turns into a telephone and back: `CursorPhone` walks both outlines in the
  same steps, so any `CursorShape` can (`AgentFace(isPhone:)`). It's one ringing and listening, and itself talking and working.
  Film it: `-tab jot -callDemo [-callBig|-callSide|-callAway|-callEnds]`.
- **Thrown to a side** (the user's design, December 23) the drop stands there small and upright: face, the bare time and the way
  out. Thrown to the middle, or touched, it's what it was (`JotCall.side`, `CallLayer.carry`). There's one drop with four forms
  (`CallLayer.Form`), and its face and its way out travel between them: don't make one view for each. Glass can't be rotated: it
  grows to the box around it and shows as a white frame, so only the face leans. The voices are read in `CallLight` alone.
  Open, it has mute, speaker, write and to one side; what's written during a call is told to the voice (`JotCall.wrote`).
- **A yes out loud**: a permission shows its card and is asked by voice too; whichever comes first counts. The app reads it from
  the person's own transcript (`SpokenAnswer`), only after they've heard it asked, and never from a model. What can't be undone,
  others will see or counts on a site takes “confirmo”; passwords and codes are only by hand; “listo” ends a step of theirs.
- **What Jot has to say on a call waits for its turn** (`JotCall.say`): told while the voice was still saying “I'm on it”, Meta
  refused it and the result was never heard. Refused all the same, it's said again.
  Try both: `-tab jot -jotScript trash -callDemo -callSays "Sí|No"` prints what would be sent.

