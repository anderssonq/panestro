<p align="center"><img src="icons/logo.svg" width="160" alt="Logo of Panestro: a window with a mohawk, taped glasses and sleepy eyes" /></p>

<h1 align="center">Panestro</h1>

<p align="center"><b>Window Organizer</b></p>

<p align="center"><i>Open a window. The rest make room.</i></p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-tested_on_27-FF2E88?labelColor=0B0B0D&logo=apple&logoColor=white" alt="Tested on macOS 27" />
  <img src="https://img.shields.io/badge/Swift-6-FF2E88?labelColor=0B0B0D&logo=swift&logoColor=white" alt="Written in Swift 6" />
  <img src="https://img.shields.io/badge/dependencies-none-FF2E88?labelColor=0B0B0D" alt="No dependencies" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-FF2E88?labelColor=0B0B0D" alt="MIT license" /></a>
</p>

<p align="center">
  <a href="docs/film.mp4"><img src="docs/demo.gif" width="960" alt="A terminal says: whoami, a lazy developer. Five windows open in a mess, Panestro starts, and they slide into a grid. A sixth window goes to the next space. The windows crash into one, which grows a mohawk and gets sleepy behind its glasses" /></a>
</p>

<p align="center"><sub>A drawing, not a recording, with invented windows. The grids are real: <code>docs/film.py</code> takes them from the code.</sub></p>

Panestro arranges the windows of your Mac by itself. It looks at how many windows each screen shows, picks the rows and the columns,
and gives each app a size that is easy to read. When a window does not fit, it goes to another space.

## Why I built it

I am lazy. I wanted the windows of my workspace in order, and I did not want to move them myself. So I made an app that does it alone.

macOS can put a window on one side, but it does not make a new grid when the next one opens. Equal parts were not enough either: a
browser needs more room than a chat. So every app has its own size here, and what does not fit gets a space of its own.

## From a new window to a new grid

| Step | What happens |
|---|---|
| **1. Notice** | It checks the screen four times per second, and waits 0.15 seconds until the change is stable. After 3 seconds with no hands on the Mac it looks less often, to save energy. |
| **2. Choose** | It leaves out dialogs, full screen windows, ignored apps and the windows you let float. |
| **3. Compare** | It tries every way to split the windows in rows, or in columns if you ask for them, and scores each one by how close every app is to its ideal size. |
| **4. Place** | The windows slide to the best grid. An app that refuses to shrink teaches it its real minimum size. |
| **5. Move out** | A window that does not fit goes to a space with room, to an empty one, or to a new one. The edge of the screen lights up on the side where it went, with the icon of the app. |

![Six grids on a wide screen: one window, two columns, three columns, two rows of two, two over three, and a sixth window alone in the next space](docs/grids.png)

On a vertical screen the same rules give rows where a wide one gets columns.

## Use

| Key | Action |
|---|---|
| `⌥⌘P` | Go to a space or a window by its name. You can choose other keys in the settings |
| `⌃⌥⌘P` | Pause, and go on |
| `⌃⌥⌘G` | Arrange now |
| `⌃⌥⌘S` | Open the settings |
| `⌃⌥⌘F` | Let this window float, or put it back in the grid |

The same actions are in the menu bar. The icon is a window with a grid, and it gets a pause badge when it is paused.

- **Go anywhere by its name.** `⌥⌘P` lists the spaces of the screen in use. Type `5` for Desktop 5, `chrome` for the windows of Chrome, or
  `5 chrome` for both, then press Enter. Minimized and hidden windows are not there. While Panestro is open, other apps do not get
  `⌥⌘P` (in Finder it shows the path bar); you can choose other keys.
- **Every window keeps its place.** Go to another space and come back: nothing has moved.
- **Your sizes stay.** Resize a window by hand and it keeps that size until the windows of that space change.
- **It waits for you.** A window goes to another space only when you have not touched the keyboard or the mouse for one second.
- **It follows you.** If the window that moves is the one in use, the screen goes with it. If not, you stay where you were.

## Why it is a Mac app now

The first version was a script for [Hammerspoon](https://www.hammerspoon.org). It worked, but a program that is on all day must cost
almost nothing, so I measured it and wrote it again in Swift.

| On an M3 Max with two displays | Lua | Swift |
|---|---|---|
| CPU with nobody at the Mac | about 3 % | 0.6 % |
| From a new window to the first move, mean of 6 | 713 ms | 383 ms |

These are small samples from one Mac. I watched the CPU for 15 seconds with Lua and for two minutes with Swift, and opened six windows
with each version. With no hands on the Mac a new window can wait up to 1.4 seconds.

## Make it yours

Open the settings with `⌃⌥⌘S`, or from the menu bar. Changes apply at once, and a small map of each display shows the result.

| Setting | What it does |
|---|---|
| **Layout**, for each display | *Automatic* finds the best rows. *Columns* uses columns up to your maximum. *Main* gives most of the screen to one window |
| **Focused window first** | Off: every window keeps its place. On: the window in use takes the first place when you come back to a space, or when a window opens or closes |
| **Priority**, for each app | *High* gets a full-height column of its own, for as many windows as fit. *Low* is the first to leave when there is no room |
| **Size**, for each app | *Compact*, *Medium* or *Wide* |
| **Ignore**, for each app | Its windows are never moved or resized |
| **Shortcut** | The keys that open the bar to go to a space or a window. Click the button and press them |
| **Motion** | *None*, *Smooth*, *Spring* or *Wave*, the duration, and the glow. With Reduce Motion on in macOS, windows do not slide |

The defaults are in [`Defaults.swift`](Sources/PanestroCore/Defaults.swift), and what you change in the settings wins over them.
There, each app has an exact size:

```swift
SizeSpec(minW: 800, minH: 480, idealW: 1200, idealH: 900, weight: 1.5)
```

| Field | What it does |
|---|---|
| `minW` `minH` | The smallest comfortable size. Raise it, and the app moves to another space sooner |
| `idealW` `idealH` | From this size on, more room does not help |
| `weight` | The part of the free room that it gets |

The limit of spaces for each screen (10) is also there. After an edit, build the app again.

## Install

You need macOS 15 or later.

**Download** (Apple Silicon): get `Panestro-X.Y.Z.zip` from [Releases](https://github.com/anderssonq/panestro/releases/latest), open it
and move Panestro to Applications. Apple has not checked this app, so macOS stops the first start: go to System Settings → Privacy &
Security, and click **Open Anyway**.

**Or build it**, with no warning and also for Intel. The Command Line Tools with Swift 6.2 or later are enough
(`xcode-select --install`); you do not need Xcode.

```sh
git clone https://github.com/anderssonq/panestro.git
cd panestro
scripts/install.sh        # builds it, puts it in /Applications and opens it
```

Then turn on Panestro in System Settings → Privacy & Security → Accessibility. Keep the shortcuts `⌃←` and `⌃→` of Mission Control
on: it uses them to change space.

- **Update:** download it again, or run `git pull` and `scripts/install.sh`. The download needs the permission again after each update:
  remove Panestro from the list of Accessibility and add it. So does a build without an "Apple Development" certificate, but there the
  script removes the old permission, and you only turn on the new one.
- **Start at login:** it does not. You can add it in System Settings → General → Login Items.
- **Uninstall:** quit it, move it to the Trash and remove it from the list of Accessibility. `defaults delete com.andersoftware.panestro`
  deletes its settings.

<details>
<summary>If you used the Hammerspoon version</summary>

Pause it or close Hammerspoon first: two of them would fight for the same windows. On its first start the app copies the settings that
you had there, and does not change them. The Lua files are in [`legacy/hammerspoon/`](legacy/hammerspoon), only as history: nobody updates them, and its settings
need `Resources/panel.html` beside them.

</details>

## What it runs and stores

- **It moves your mouse** for about 3 seconds when a window changes space. macOS 27 ignores the direct way, so it holds the title bar
  and presses `⌃→`, like a person. Pause and quit let go of the button.
- **It opens Mission Control** for a moment when it needs a new space.
- **It reads names, sizes and positions of windows**, never what is inside them.
- **It sends nothing.** There is no network code, and it does not update itself. The two links in About open in your browser.
- **It uses private functions of macOS** to know which space each window is in, and the titles of those in other spaces. Apple does not document them.
- **It stores your settings** in the preferences of `com.andersoftware.panestro`. The order of the windows and the learned sizes stay in
  memory, until you quit.

## What it is not

- **Not a window manager for every app.** Some apps can refuse the accessibility API; Claude did at times. It cannot move their windows, so it
  leaves their place free. If one covers more than three quarters of the screen, the others go over it.
- **Not a cleaner.** It creates spaces and does not remove the empty ones.
- **Not safe from macOS updates.** Moving windows between spaces depends on private functions and on how Mission Control works today.
- **Not for the App Store.** The private functions and the control of other apps do not fit its rules.
- **Not tested before macOS 27**, on an Intel Mac, or with more than two screens.

## Work on it

[How Panestro works inside](docs/ARCHITECTURE.md) explains the layers, the order of the windows and the move between spaces.

| Path | What |
|---|---|
| `Sources/PanestroCore/` | The math of the grid and the animation, the search of the jump bar, the defaults and the settings. No windows here, so tests cover it |
| `Sources/Panestro/GridController.swift` | The conductor: watches and decides |
| `Sources/Panestro/SpaceMover.swift` | Carries windows between spaces, and creates spaces |
| `Sources/Panestro/Animator.swift`, `Overlay.swift` | Slide the windows; draw the glow and the messages |
| `Sources/Panestro/SettingsPanel.swift`, `ShortcutRecorder.swift`, `Resources/panel.html` | The settings window; the keys that you choose |
| `Sources/Panestro/JumpPanel.swift`, `JumpList.swift` | The bar to go to a space or a window; what it lists |
| `Sources/Panestro/AboutPanel.swift`, `Palette.swift` | The About window; the colors of the logo |
| `Sources/Panestro/System/` | What it asks macOS: windows, Accessibility and spaces |
| `Tests/` | The tests. 900 grids must match the answers of the Lua version |
| `legacy/hammerspoon/` | The first version, in Lua. The tests and the pictures of this page still use its math |
| `icons/`, `docs/` | The logo and the menu bar icon; the architecture, the pictures of this page and what draws them |

```sh
swift test                # the math, the search and the settings
scripts/build-app.sh      # builds and signs build/Panestro.app
scripts/package.sh        # makes the zip of a release
scripts/make-icon.sh      # makes the app icon from icons/logo.svg (needs librsvg)
python3 docs/film.py      # makes the pictures of this page again (needs Neovim, Pillow, ffmpeg and librsvg)
```

Changes reach `main` by pull request. The version is the git tag (`vX.Y.Z`, [SemVer](https://semver.org)): the build script reads it, and
About shows it. A copy without the tags, such as a ZIP, shows 0.0.0. Each version has its notes in
[Releases](https://github.com/anderssonq/panestro/releases).

## Thanks

- **[Hammerspoon](https://www.hammerspoon.org)**, where Panestro was born, for opening macOS to a few files of Lua.
- **[Amethyst](https://github.com/ianyh/Amethyst)**, whose notes on spaces in macOS 15 said early what would not work.

## License

[MIT](LICENSE).

Panestro is a personal project. It has no affiliation with Apple or Hammerspoon.
