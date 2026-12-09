# Cosmo

A menu bar task app for macOS with a pixel mascot. Say or type what you need to do and Cosmo files it as a task, habit, reminder or deadline. It plans daily prep for big deadlines and nudges you when you drift off task. The AI runs on your Mac (Qwen 3.5 4B through MLX); nothing leaves it.

**Requires** macOS 26 or later on an Apple Silicon Mac (M1 or newer).

## Install

```sh
curl -fsSL https://raw.githubusercontent.com/DarrenChan99/Task-Stack/mvp/scripts/install-remote.sh | bash
```

This downloads the latest release into `/Applications/Cosmo.app` and opens it. Run it again to update.

## First run

1. **Accessibility:** System Settings › Privacy & Security › Accessibility › turn on Cosmo. Lock in and Stats use it to see which app or site you're on.
2. **Calendar:** allow access when asked, so your deadlines and events show up.
3. **AI model:** click the gauge in the menu bar › the sliders icon (Settings) › Agents › **Download (3 GB)**. Until it finishes, Cosmo uses simple rules and Apple's on-device model where available.

## Moving to a new Mac

Cosmo keeps a copy of your data in iCloud Drive (`iCloud Drive/Cosmo`) and offers it to the other Mac at launch.

1. **Old Mac:** quit Cosmo (right-click the menu bar gauge › Quit Cosmo). Quitting saves the latest copy. Wait until Finder shows `iCloud Drive/Cosmo` fully uploaded.
2. **New Mac:** sign in to the same Apple Account and turn on iCloud Drive *before* installing. Without it, Cosmo doesn't sync.
3. Install (above) and click **Load** on "Load newer data from …". No prompt? The copy hasn't downloaded yet. Wait, then quit and reopen Cosmo.
4. Redo the first-run steps: permissions and the model download. Your accent, mascot and capture shortcut (Settings) don't carry over.

Used Migration Assistant instead? Quit Cosmo and run `defaults delete app.cosmo.Cosmo syncMacId` before opening it. Otherwise both Macs share an ID and overwrite each other's copy.

## Build from source

Needs the Xcode 26 command line tools (`xcode-select -p` pointing at them) and Xcode.app in `/Applications`, which supplies the Metal compiler.

```sh
scripts/install.sh    # release build → /Applications/Cosmo.app, then launches it
scripts/test.sh       # unit tests
```
