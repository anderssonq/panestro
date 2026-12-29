<h1 align="center">Panestro</h1>

<p align="center"><b>Window Organizer</b></p>

<p align="center"><i>Open a window. The rest make room.</i></p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-tested_on_27-7CC0FF?labelColor=0D3D6E&logo=apple&logoColor=white" alt="Tested on macOS 27" />
  <a href="https://www.hammerspoon.org"><img src="https://img.shields.io/badge/runs_on-Hammerspoon-7CC0FF?labelColor=0D3D6E" alt="Runs on Hammerspoon" /></a>
  <img src="https://img.shields.io/badge/Lua-5.4-7CC0FF?labelColor=0D3D6E&logo=lua&logoColor=white" alt="Written in Lua" />
</p>

<p align="center">
  <img src="docs/demo.gif" width="960" alt="Panestro: a browser fills the screen, then a terminal, a chat, notes and an editor open one by one and the grid changes each time; a sixth window does not fit and goes to the next space" />
</p>

<p align="center"><sub>A drawing, not a recording. The sizes are real: <code>docs/film.py</code> takes them from <code>layout.lua</code>.</sub></p>

Panestro arranges the windows of your Mac by itself. It looks at how many windows each screen shows, picks the rows and the columns,
and gives each app a size that is easy to read. When a window does not fit, it goes to another space.

## Why I built it

I wanted my windows in rows and columns, by how many there are on the screen, with no work from me. macOS can put a window on one
side, but it does not make a new grid when the next one opens.

Equal parts were not enough. A browser needs more room than a chat, and what matters is that each app is comfortable to read. So
every app has its own size here, and what does not fit gets a space of its own.

## From a new window to a new grid

| Step | What happens |
|---|---|
| **1. Notice** | It checks the screen every 0.4 seconds, and waits until the change is stable. |
| **2. Choose** | It leaves out dialogs, full screen windows, ignored apps and the windows you let float. |
| **3. Compare** | It tries every way to split the windows in rows, or in columns if you ask for them, and scores each one by how close every app is to its ideal size. |
| **4. Place** | The windows slide to the best grid. An app that refuses to shrink teaches it its real minimum size. |
| **5. Move out** | A window that does not fit goes to a space with room, to an empty one, or to a new one. The edge of the screen lights up on the side where it went, with the icon of the app. |

![Six grids on a wide screen: one window, two columns, three columns, two rows of two, two over three, and a sixth window alone in the next space](docs/grids.png)

On a vertical screen the same rules give rows where a wide one gets columns.

## Use

| Key | Action |
|---|---|
| `⌃⌥⌘P` | Pause, and go on |
| `⌃⌥⌘G` | Arrange now |
| `⌃⌥⌘S` | Open the settings |
| `⌃⌥⌘F` | Let this window float, or put it back in the grid |

The same actions are in the menu bar. The icon is a window with a grid, and it gets a pause badge when it is paused.

- **Your sizes stay.** Resize a window by hand and it keeps that size until the windows of that space change.
- **It waits for you.** A window goes to another space only when you have not touched the keyboard or the mouse for one second.
- **It follows you.** If the window that moves is the one in use, the screen goes with it. If not, you stay where you were.

## Make it yours

Open the settings with `⌃⌥⌘S`, or from the menu bar. Changes apply at once, and a small map of each display shows the result.

| Setting | What it does |
|---|---|
| **Layout**, for each display | *Automatic* finds the best rows. *Columns* uses columns up to your maximum. *Main* gives most of the screen to one window |
| **Priority**, for each app | *High* gets a full-height column of its own, for as many windows as fit. *Low* is the first to leave when there is no room |
| **Size**, for each app | *Compact*, *Medium* or *Wide* |
| **Ignore**, for each app | Its windows are never moved or resized |
| **Motion** | *None*, *Smooth*, *Spring* or *Wave*, the duration, and the glow. With Reduce Motion on in macOS, windows do not slide |

The defaults are in [`config.lua`](config.lua), and what you change in the settings wins over them. There, each app has an exact size:

```lua
{ minW = 800, minH = 480, idealW = 1200, idealH = 900, weight = 1.5 }
```

| Field | What it does |
|---|---|
| `minW` `minH` | The smallest comfortable size. Raise it, and the app moves to another space sooner |
| `idealW` `idealH` | From this size on, more room does not help |
| `weight` | The part of the free room that it gets |

The spaces for each screen (10) are also there. After an edit, choose "Reload configuration" in the menu.

## Install

You need macOS and [Homebrew](https://brew.sh).

```sh
brew install --cask hammerspoon
git clone https://github.com/anderssonq/panestro.git ~/.hammerspoon   # the folder must not exist
open -a Hammerspoon
```

Then turn on Hammerspoon in System Settings → Privacy & Security → Accessibility. Keep the shortcuts `⌃←` and `⌃→` of Mission Control
on: it uses them to change space.

It does not start at login. To change that, run `hs -c 'hs.autoLaunch(true)'`.

## What it runs and stores

- **It moves your mouse** for about 3 seconds when a window changes space. macOS 27 ignores the direct way, so it holds the title bar
  and presses `⌃→`, like a person. Pause and reload let go of the button.
- **It opens Mission Control** for a moment when it needs a new space.
- **It reads names, sizes and positions of windows**, never what is inside them.
- **It sends nothing.** The script has no network calls. Hammerspoon has its own updates and settings.
- **It stores your settings**, in the preferences of Hammerspoon on this Mac. The order of the windows and the learned sizes stay in
  memory, until the next reload.

## What it is not

- **Not a window manager for every app.** Some apps, such as Claude, refuse the accessibility API. It cannot move their windows, so it
  leaves their place free. If one covers more than three quarters of the screen, the others go over it.
- **Not a cleaner.** It creates spaces and does not remove the empty ones.
- **Not safe from macOS updates.** Moving windows between spaces depends on how Mission Control works today.
- **Not tested before macOS 27**, or with more than two screens.

## Work on it

| Path | What |
|---|---|
| `init.lua` | The conductor: watches, decides, menu and keys |
| `layout.lua` | The math of the grid. It calls nothing from Hammerspoon, so it runs in any Lua |
| `spacemover.lua` | Carries windows between spaces, and creates spaces |
| `animator.lua`, `motion.lua` | Slide the windows and draw the glow; the curves, in plain Lua |
| `panel.lua`, `panel.html` | The settings window |
| `settings.lua` | Joins the defaults with what you changed, in plain Lua |
| `config.lua` | The defaults |
| `icons/` | The menu bar icon, its SVG source and the proposals it was chosen from |
| `docs/` | The pictures of this page and what draws them |

```sh
stylua --check *.lua docs/*.lua
nvim -l layout_test.lua   # ends with "layout ok"
nvim -l settings_test.lua # ends with "settings ok"
python3 docs/film.py      # makes the pictures of this page again (needs Pillow and ffmpeg)
```

## Thanks

- **[Hammerspoon](https://www.hammerspoon.org)**, for opening macOS to a few files of Lua.
- **[Amethyst](https://github.com/ianyh/Amethyst)**, whose notes on spaces in macOS 15 said early what would not work.

Panestro is a personal project. It has no affiliation with Apple or Hammerspoon.
