<img src="App/Clew/Assets.xcassets/AppIcon.appiconset/icon_128.png" width="96" alt="Clew's icon, a red Daruma doll">

# Clew

**A thread through your day.** Clew is a Mac menu bar app that shows today's list, so
what's left and what's done are always one glance away.

Built for an ADHD brain: minimal text, visible progress, no streaks, no shame.

[Latest release](https://github.com/Zihao-Qi/Clew/releases/latest) · macOS 14 or later

- [Install](#install)
- [First five minutes](#first-five-minutes)
- [What it can do](#what-it-can-do)
- [Chrome extension](#chrome-extension)
- [Your data and privacy](#your-data-and-privacy)
- [Develop](#develop)

## Install

You need [Homebrew](https://brew.sh).

```sh
brew tap zihao-qi/clew https://github.com/Zihao-Qi/Clew
brew trust zihao-qi/clew      # once: Homebrew asks before using a third-party tap
brew install --cask clew
```

**macOS blocks Clew the first time you open it**, because it isn't notarized by Apple. To
allow it, open **System Settings › Privacy & Security** and click **Open Anyway** next to
Clew. You'll need to do this again after each update.

**After an update macOS may ask for your password**, saying Clew wants to use information in
your keychain (your paired browser, your ChatGPT sign-in). Type your Mac login password and
click **Always Allow**. Clew works while it waits; only the browser and AI don't.

| To | Run |
|---|---|
| Update | `brew update && brew upgrade --cask clew` |
| Uninstall and keep your data | `brew uninstall --cask clew` |
| Uninstall and **delete your data** | `brew uninstall --zap --cask clew` |

## First five minutes

1. Open Clew. It has no window or Dock icon: look for a small checklist in the menu bar,
   which becomes a progress ring once you have tasks for today. Click it, or press **⌘.** from any app.
2. Click **Add** and choose a type:

   | Type | What it's for |
   |---|---|
   | **Today** | Something to do once. It stays on Today until you tick it. |
   | **Habit** | Something that repeats: daily, on chosen weekdays, or a number of times a week. |
   | **Goal** | A total to reach, one +1 at a time, like "30 videos". |
   | **Later** | Something for another day. You can pick the day, or leave it open. |

   Goals and Later items appear under **Goals & Later**, below today's tasks.

3. Click a circle to tick a task. For a goal, each click adds one.
4. Double-click a row to see its details and history. Right-click it for more actions.

### Keyboard

| Keys | What they do |
|---|---|
| **⌘.** | Open or close the list, from any app |
| **⌥⌘.** | Write a note, from any app |
| **↑** **↓** | Move through the list |
| **Space** | Tick the selected row |
| **Return** | Open its details |
| **→** **←** | Show or hide its steps |
| **Delete** | Delete it (you can undo) |

You can change the first two in Settings › General.

## What it can do

**Plan the day**
- **Timeline:** drag tasks onto today's hours, next to your calendar events. You can also
  plan later days, or record what you did on earlier ones.
- **Steps and priorities:** break a task into small steps, and mark what matters most.
- **Board:** click the calendar button in the menu to see your week or month, and drag
  unfinished one-off tasks to today or a later day.

**Get going**
- **Next:** can't choose? With two or more tasks left today, Clew picks one to do now and
  says why.
- **Focus timer:** work on one task for 15, 30 or 45 minutes.
- **Notes:** write a thought down without losing your place, and turn it into a task later.
- **Reminders and summaries:** off until you turn them on, and a task reminds you at most
  once a day.
- **Alerts:** a focus timer tells you when time is up. Tasks on the timeline alert you when
  they start, and are ticked when their time is up; a habit with a set time asks "Done?"
  instead. You can turn timeline alerts off in Settings › Notifications.

**See your progress**
- **Reflect:** choose how today felt, and add a few words if you like.
- **History** (in Settings): a ring for each day showing how much you got done, the goals you
  reached, and the Daruma you earned. Daruma are Japanese dolls for keeping a goal; Clew gives
  you one at each milestone.

**Optional extras**
- **Reading and watching lists:** your YouTube Watch Later, X bookmarks and saved articles,
  through the [Chrome extension](#chrome-extension).
- **AI:** suggests steps for a task and turns notes into tasks, using your own ChatGPT
  plan. It's off until you sign in, and your list changes only when you click.

## Chrome extension

The extension brings your YouTube Watch Later and X bookmarks into Clew, and saves web
pages to read later. Install it on the same Mac as Clew.

1. Download `Clew-Extension-<version>.zip` from the
   [latest release](https://github.com/Zihao-Qi/Clew/releases/latest) and unzip it
   somewhere it can stay.
2. In Chrome, open `chrome://extensions` and turn on **Developer mode**.
3. Click **Load unpacked** and choose the `Clew Extension` folder.
4. In Clew, open **Settings › Browser** and click **Pair Chrome…**. Type the code into the
   extension's popup.

Then:

- **YouTube and X:** open your Watch Later or X bookmarks page in Chrome to import it. New X
  bookmarks you make in Chrome are added right away.
- **Articles:** click the extension's button on any web page, then **Save to Clew**. If
  it then offers **Track reading on** that site, click it to have Clew count how far you read
  and reopen the page there.

**To update**, put the new folder in the same place as the old one and click the reload arrow in
`chrome://extensions`. Homebrew updates only the app, not the extension.

## Your data and privacy

Your data is stored on your Mac. There is no Clew account and no tracking.

**Clew goes online only to:**
- get the title of a link you paste as a new task
- check GitHub for updates, if you turn that on or click **Check Now**
- talk to OpenAI, if you sign in with ChatGPT: to sign you in and out, list the models you can
  use, and make the suggestions you ask for

**What a suggestion sends to OpenAI:**
- the task and its steps, or the note, that you ask about
- up to 20 open notes at once, only if you allow **All your open notes** in Settings › AI and
  click **Sort with ✨**
- what Clew remembers about how you work, which you can see and delete in Settings › AI
- for tasks, sometimes recent activity, such as tasks you ticked, ratings and focus time

The words you write in Reflect are never sent.

The Chrome extension talks to Clew only within your Mac.

**Backups:** Clew saves a copy of your tasks, notes and history every day. To bring one back,
or export your data as JSON, open **Settings › Data**. Neither includes what the AI remembers
or your AI settings.

**Trash:** you can restore deleted tasks, habits, goals and notes from **Settings › Trash** for
30 days. After that they leave the list, but Clew doesn't erase them by itself. To erase one,
click the trash button beside it. To erase all of them, older ones too, click **Empty Trash**: it
also clears the steps you deleted from tasks. The words go from Clew and from its backups on this
Mac, and the days you did them still count.
Exported files and Time Machine copies keep what they have.

## Develop

Clew is written in Swift 6 and SwiftUI. The Chrome extension is TypeScript.

You need the full Xcode app, version 26 or later, and
[XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`). Apple's Command
Line Tools alone aren't enough.

### Build and install the app

This script builds for Apple silicon Macs only.

```sh
scripts/install-local.sh --launch
```

It builds Clew, quits any copy that's running, installs the new one in `~/Applications` and
opens it. **It uses your real Clew data**, not a test copy.

The first run also creates a signing certificate called "Clew Local Development". macOS won't
trust it yet, so that build is signed without it. To stop macOS asking for permissions again
after each build:

1. In Keychain Access, open the certificate from the **login** keychain.
2. Set **Trust › Code Signing** to **Always Trust**.
3. Close the window and enter your password, which saves the change.
4. Run the script again.

### Build the extension

You need [Bun](https://bun.sh). CI uses version 1.4.4; an older one may rewrite `bun.lock`.

```sh
cd Extension
bun install
bun run typecheck
bun test
bun run build
```

Load `Extension/dist` in Chrome, following the [steps above](#chrome-extension).

### Test

```sh
swift test                      # the code in Sources, without the app
python3 -I scripts/lint.py .    # run before each pull request
```

The app has its own checks, which use test data and need a logged-in Mac. Make a Debug build
first:

```sh
xcodegen generate
xcodebuild -project Clew.xcodeproj -scheme Clew -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath DerivedData CODE_SIGN_IDENTITY=- build

scripts/run-app-checks.sh --changed       # what your branch affects; all without --changed
bash scripts/check-open-shortcut.sh       # a shortcut that can't be registered
bash scripts/check-open-shortcut-ui.sh    # opening the list by shortcut, and changing it
```

If you changed any text in the app, also run `scripts/sync-strings.py DerivedData` after the
build. [AGENTS.md](AGENTS.md) lists the other checks a pull request needs.

### Find your way around

| Folder | What's in it |
|---|---|
| `App/Clew` | The Mac app: menu, windows, settings |
| `Sources/ClewDomain` | The basic rules, with no storage or clock |
| `Sources/ClewCore` | Everything Clew can do; the app and extension both go through it |
| `Sources/ClewStore` | The SQLite database and backups |
| `Sources/ClewGateway` | The local connection to the Chrome extension |
| `Sources/ClewAI`, `Sources/ClewAgent` | ChatGPT sign-in and AI suggestions |
| `Extension` | The Chrome extension |
| [`Contract/v1`](Contract/v1/README.md) | The messages the app and extension exchange |
| `Tests`, `scripts` | Tests, checks and build scripts |

Before you change code, read:

- [AGENTS.md](AGENTS.md): how to work on Clew, for people and AI agents
- [SPEC.md](SPEC.md): what every feature does, and why
- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md): how the code fits together
- [docs/AGENT.md](docs/AGENT.md): how the AI features work

### Release

For the maintainer:

1. In a pull request, set the new version, such as `1.20.0`, in `project.yml`
   (`MARKETING_VERSION`), and raise `CURRENT_PROJECT_VERSION` by one.
2. After it's merged, push the tag `v<version>`. GitHub Actions builds the app and the
   extension.
3. Approve the run on GitHub (**Actions › Release › Review deployments**). Only then is the
   app signed, checked and published.
4. Run `scripts/release-cask.sh <version>` and open a pull request with the change to
   `Casks/clew.rb`. Homebrew offers the update once it's merged.
5. If the release has a new data format (a new migration in `Schema.swift`), run
   `scripts/make-old-data.sh v<version>` and open a pull request with the new file and what
   it must read as (`OldDataTests`, where `unreleased` goes back to nil).

To try the app build locally, run `scripts/release-build.sh <version>`. The result isn't
signed with Clew's certificate; to use a build, see
[Build and install the app](#build-and-install-the-app).
