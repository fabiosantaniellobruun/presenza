<p align="center">
  <img src="docs/cover.gif" alt="Presenza: a black fluid closes in over a Mac's screen from the edges, then a padlock shuts on the black" width="880">
</p>

# Presenza

**Your Mac locks itself when you get up.**

Presenza is a small menu bar app for macOS. It watches the camera and, once it can't see you, a
warning with a countdown grows out of the notch, then the screen locks. If you had only turned away
for a moment, click **Cancel**.

> The interface is in **English** and **Italian**: it follows the system language, or you pick one
> in Settings. [README in italiano](README.it.md).

## It's not a security tool

Presenza doesn't make your Mac any safer, and it has plenty of holes, some of them obvious: it
recognises *a* person, not *you*, so it has nothing to say to whoever sits down in front of it;
touching the keyboard or mouse during the countdown cancels the lock; and it can be paused or quit
from the menu bar. Take it for what it is: a small, friendly utility for anyone who often forgets to
lock their computer at the office and would rather not get pranked by a passing colleague, or leave
their things in view on the desktop. To actually protect your Mac, lock it yourself (Control-Command-Q)
and set a short delay before it locks on its own in System Settings.

## Requirements

- macOS 14 Sonoma or later, on an Apple silicon or Intel Mac.
- A camera: the Mac's own or an external one.

## Install

1. Download `Presenza-1.1.1.dmg` from the [latest release](https://github.com/fabiosantaniellobruun/presenza/releases/latest).
2. Open it and drag **Presenza** into **Applications**.
3. Launch Presenza and allow camera access when macOS asks. Presenza lives in the menu bar, as an
   eye icon (there is no Dock icon).

### The first launch

Presenza is not signed with a paid Apple Developer ID, so macOS cannot verify it and blocks it the
first time. You only need to allow it once:

1. Open Presenza. macOS says it was not opened because Apple could not verify it: click **Done**.
2. Open **System Settings → Privacy & Security** and scroll down to *Security*: next to
   "Presenza.app was blocked to protect your Mac", click **Open Anyway**, then confirm with your
   password or Touch ID.

Or, in Terminal, remove the quarantine flag that the browser added to the download:

```bash
xattr -dr com.apple.quarantine /Applications/Presenza.app
```

## Using it

- While you use the keyboard, mouse or trackpad the camera stays off: you're there. It comes on after
  5 seconds without touching them, and once on it stays on for at least 30.
- When the camera sees neither your face nor your head and shoulders, **"Heading out?"** appears at
  the top of the screen with the seconds left. In the last three, a black fluid closes in from the
  edges of every screen; on the black a padlock shuts with a clack, then the screen locks. With
  **Reduce motion** on, a plain fade replaces the fluid.
- **Cancel** stops the lock and leaves you alone for 30 seconds. If you come back before the lock, it
  stops by itself; touching the keyboard or mouse is as good as **Cancel**.
- When you're back, unlock your Mac as usual: Touch ID, Apple Watch or password. Presenza doesn't
  unlock: macOS doesn't allow it, and it wouldn't be safe, since it recognises *a* person, not *you*.
- From the eye menu: **Pause**, **Lock Now** and **Settings…**, where you choose how many seconds
  to wait before locking (3 to 60, 8 by default), the language, and whether Presenza opens at login.

## Privacy

Camera frames are analysed on your Mac, one per second, with Apple's Vision framework. They are
never saved or sent anywhere: Presenza doesn't use the network. The camera is off while you use
the keyboard or mouse, while the screen is locked and while Presenza is paused. All Presenza reads
from the keyboard and mouse is how many seconds ago you last touched them, never what you type.

## Uninstall

If you set it to open at login, turn that off in Settings first. Then quit Presenza from the eye
menu and drag it to the Trash. Its preferences can be removed with
`defaults delete it.fabiosbruun.Presenza`.

## Build from source

You need Xcode 26 or later (for `swiftc`, and for `actool`, which compiles the icon).

```bash
./build.sh
```

builds `Presenza.app`, signed ad hoc, and runs its self-check.

```bash
./build.sh dmg
```

also builds `dist/Presenza-<version>.dmg`, to share.

The padlock is a ready-made video, `Lock.mov`. To change it, use the path tracer that rendered it,
[`tools/render-lock.swift`](tools/render-lock.swift) (needs ffmpeg).

## License

[MIT](LICENSE) © 2026 Fabio Santaniello Bruun
