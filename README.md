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

Moving from another Mac? Cosmo offers your data from its iCloud Drive snapshot at launch.

## Build from source

Needs the Xcode 26 command line tools.

```sh
scripts/install.sh    # release build → /Applications/Cosmo.app, then launches it
scripts/test.sh       # unit tests
```
