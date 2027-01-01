# How Panestro works inside

Panestro is a menu bar app in Swift 6 with AppKit and no dependencies. It looks at the screen on a timer, decides a grid for the space
that each display shows, and moves the windows through Accessibility.

## Layers

Each layer uses the ones below it. The exception is `Overlay`: the conductor calls it to draw the glow.

| Layer | Files | What it does |
|---|---|---|
| Interface | `AppDelegate`, `Hotkeys`, `ShortcutRecorder`, `SettingsPanel` + `Resources/panel.html`, `SettingsStore`, `AboutPanel`, `JumpPanel`, `JumpList`, `Overlay`, `AppInfo`, `Palette` | Menu, shortcuts, settings, the jump bar, glow and messages |
| Conductor | `GridController` | Watches, decides which windows enter the grid and which one has to leave |
| Hands | `Animator`, `SpaceMover` | Slide the windows; carry one to another space |
| System | `System/WindowList`, `System/AXWindow`, `System/Spaces` | What it asks macOS: Quartz, Accessibility and SkyLight |
| Core | `PanestroCore`: `Layout`, `Slots`, `Motion`, `ChangeWatch`, `Retry`, `Pause`, `JumpSearch`, `Shortcut`, `Defaults`, `Settings` | Decisions with no windows and no AppKit, so tests cover them |

## From a change to a grid

1. `GridController.tick` runs every 0.25 s. After 3 s with no hands on the Mac, it skips four of each five.
2. It makes a *signature*: the ids of the windows, the display of each one, the visible spaces and the free area of each display. The sizes are
   not there, so a window that you resize by hand keeps its size; only those of windows that nothing can move are. `ChangeWatch` accepts a new signature when it lasts 0.15 s.
3. `managedWindows` leaves out dialogs, full screen windows, ignored apps and floating windows. The place of a window that refuses
   Accessibility stays free.
4. `Slots` puts them in order (next section), and `Layout` tries every split in rows or columns and keeps the one with the best score.
5. `Animator` slides the windows, with one queue for each app, so that a slow app does not stop the others.
6. Then it reads the real sizes. An app that refused to shrink gets a larger minimum size, until Panestro quits.

## The order of the windows

`Slots` remembers the place of each window in each space.

- A window that is not on screen for a moment keeps its place. That happens to all of them while the space changes, and also to a
  minimized or hidden window.
- It loses its place when it closes or goes to another space.
- A native tab takes the place of the tab that it replaces.
- New windows go last. A higher priority always goes first.
- On the first look at a space, `Reading` takes the order from the positions on the screen.
- With *Focused window first*, the window in use takes the first place when you come back to the space, or when a window opens or
  closes. A click alone never moves anything.

## To another space

macOS 27 ignores the direct ways to move a window of another app to a space, so `SpaceMover` does what a person does: it waits until you
touch nothing for one second, holds the title bar, presses `⌃→` or `⌃←` and lets go. When no space has room, it presses the button of
Mission Control that adds one. If you were using that window, the screen stays with it; if not, it comes back.

Every wait can be cancelled, and pause, quit and signals always let go of the mouse button.

## Go to a space or a window

`⌥⌘P`, or the keys chosen in the settings, opens `JumpPanel`, which takes the keyboard without making Panestro the app in front. `JumpList` reads the spaces of the screen and
their shown windows, and `JumpSearch` finds and sorts them. The titles come a moment later, each app in its own thread.

`GridController.jump` runs as a move, so the grid waits. It always presses `⌃→` or `⌃←` first, several times in a row, and gives the focus
to the window once its space is there: to focus a window of another space directly does not always change the space. While the
bar is open no window leaves for another space, and opening it stops one that is on its way, and then the bar waits until the spaces are still for one second.

## Private functions

| Function | For |
|---|---|
| `SLSMainConnectionID`, `SLSCopyManagedDisplaySpaces`, `SLSCopySpacesForWindows`, `SLSCopyWindowsWithOptionsAndTags` | The spaces, and the windows of each one |
| `_AXUIElementGetWindow` | The id of an Accessibility window |
| `_AXUIElementCreateWithRemoteToken` | The titles of the windows in spaces that are not visible. Without it the jump bar shows the name of the app |
| `CoreDockSendNotification` | Open and close Mission Control |

`System/Spaces.swift` loads the SkyLight ones at the start. If one is missing, Panestro says so and does nothing.

## Data

The settings are in the preferences of `com.andersoftware.panestro`. `Settings` keeps only known fields with valid values, and
`resolve()` puts them over `Defaults`. The order of the windows and the learned sizes are only in memory. There is no network code.
