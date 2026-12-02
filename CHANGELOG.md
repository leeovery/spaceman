# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [2.2.0] - 2026-12-02

Mission Control labels now follow the Spaces Bar more closely on macOS 27, including when you hover over it.

✨ Added
- Labels now ride along as the bar's names grow into thumbnails when the pointer enters, with the first moments hidden where they can't be matched.
- Labels follow thumbnails sliding back to the middle after the pointer leaves an off-centre bar, instead of vanishing for the slide.

🔧 Changed
- Labels are kept close to where the screen actually shows the bar's names row, so they sit over the right place more often during opens, closes and swipes.
- Labels no longer step back against the fingers when a swipe is let go: they carry on smoothly into the finish or spring-back.
- Labels are made fully clear when hidden, so none linger on the desktop after Mission Control closes.
- The app icon is updated.

🐛 Fixed
- Labels now stay in step on setups with two displays, where a bar's thumbnails sliding or growing on one display was tracked against the wrong bar.
- Labels no longer go out of place when the host rebuilds the thumbnails, or when a desktop is added or removed.
- Vertical space switching now uses 3 grid columns until Preferences saves a value, instead of failing when none was set.

## [2.1.1] - 2026-12-01

Mission Control labels now work on macOS 27, following the Spaces Bar as it opens, closes and moves.

✨ Added
- Mission Control name labels on macOS 27 — they follow WindowManager's Spaces Bar as it opens, closes, slides with trackpad swipes and grows into thumbnails.
- Optional Screen Recording on macOS 27 — labels track the names row more closely, with a Preferences note explaining it and asking for a restart after allowing it.
- Homebrew cask packaging for installing Spaceman.

🔧 Changed
- On macOS 27 the native label look stays unavailable, so labels use the spaces' colours there.

## [2.1.0] - 2026-11-28

Mission Control labels now stay correct on Spaces Bars with many desktops, where macOS magnifies thumbnails under the pointer.

✨ Added
- Labels on magnifying Spaces Bars — names appear under the hovered thumbnail, and follow it as thumbnails resize under the pointer.
- Caption looks and magnification settings are remembered between launches — the first Mission Control session after a launch is labelled from the first frame.
- Labels for desktops you never named in the spaces' colours style — every desktop now gets one.
- Clicking off the bars to close Mission Control now slides the labels up in step with the bar.

🔧 Changed
- Labels ride the bar's grow from names to thumbnails in step with macOS's own captions.
- Native-look labels no longer borrow a caption look captured at another bar height — this avoids mismatched text size and plate colour.
- Labels follow the dragged thumbnail and desktop add/remove more reliably, including for unlabelled desktops and repeated titles.
- Label windows are prepared when Mission Control starts, so labels reach the screen on time.

🐛 Fixed
- Fixed a deadlock that could hang the app when preferences changed while space names were being saved.
- Labels no longer appear off-position when a screen was captured while the bar was still moving.
- Mission Control now reopens with the bar of names, not the last grown thumbnails.
- Captions are re-read after switching to a space with a different wallpaper.

## [2.0.0] - 2026-11-25

Initial release.
