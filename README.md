<p align="center">
  <img src="docs/icon.png" width="128" alt="RedNight icon">
</p>

<h1 align="center">RedNight</h1>

<p align="center">
  <b>A true red light filter for macOS.</b><br>
  Like Night Shift, but instead of only warming your screen it removes green and blue light completely.
</p>

<p align="center">
  <a href="https://github.com/jackobV/redlightfilterformac/releases/latest"><b>Download</b></a> ·
  <a href="#build-from-source">Build from source</a> ·
  <a href="#how-it-works">How it works</a>
</p>

<p align="center">
  <img src="docs/menu.png" width="300" alt="RedNight menu with live light spectrum">
</p>

---

## Why red instead of Night Shift?

Your body clock gets its "it's still daytime" signal mostly from **melanopsin**, a light sensor in the eye that responds most strongly to blue-cyan light (around 480–490 nm) and still noticeably to green.

Night Shift only lowers the color temperature. Even at its warmest setting, the screen still gives off a lot of green light and some blue. RedNight sets the green and blue channels to **zero**, so the only light from the pixels comes from the red subpixels (around 610–650 nm). Melanopsin barely responds to light in that range.

| Screen light | Night Shift (warmest) | RedNight (100%) |
| --- | --- | --- |
| Blue | reduced | **off** |
| Green | mostly kept | **off** |
| Red | kept | kept |

The menu shows a **live spectrum chart**: the grey outline is what a typical Mac display gives off normally, the colored area is what's left with your current settings, and the dashed line is the eye's body-clock sensitivity. Move the sliders and the chart and percentages update.

> The spectrum is a model of a typical wide-gamut (P3) Mac display. It doesn't measure your actual panel. The percentages are estimates meant to show the effect, not lab results.

## Features

- **True red mode.** Green and blue are removed entirely, not just tinted.
- **Live spectrum chart** showing how much blue and body-clock light you're cutting.
- **Red strength.** Back it off if you need a bit of color. Partial strength looks warm orange, not pink.
- **Dims the real backlight**, not just the pixels, on built-in and Apple displays. That cuts total light *and* the glow on black backgrounds. Below the lowest backlight step it keeps dimming the pixels, so it can go darker than the brightness keys allow. Your normal brightness comes back when the filter turns off.
- **Schedule.** Turns on and off at set times with a slow 20-second fade. A manual toggle holds until the next scheduled change.
- **Global shortcut ⌃⌥⌘R** to toggle from anywhere.
- **Launch at login.**
- Works on every connected display, including full-screen apps and the menu bar.
- Needs **no permissions**, makes no network requests, and has no tracking. It's about 1 MB.
- If RedNight quits or crashes, macOS restores your normal colors automatically.

Requires macOS 13 Ventura or later. Runs natively on Apple Silicon and Intel.

## Install

### Download

1. Download **RedNight.zip** from the [latest release](https://github.com/jackobV/redlightfilterformac/releases/latest).
2. Unzip it and drag **RedNight.app** into your **Applications** folder.
3. Open it. RedNight isn't notarized by Apple (that needs a paid developer account), so macOS blocks it the first time. To allow it:
   - Go to **System Settings → Privacy & Security**, scroll down, and click **Open Anyway** next to the RedNight message, **or**
   - run this once in Terminal:
     ```sh
     xattr -dr com.apple.quarantine /Applications/RedNight.app
     ```
4. A 🌙 moon appears in your menu bar. Click it and flip the switch.

### Build from source

You need the Xcode Command Line Tools (`xcode-select --install`). The full Xcode app isn't required.

```sh
git clone https://github.com/jackobV/redlightfilterformac.git
cd redlightfilterformac
./build.sh --install          # builds and copies to ~/Applications
open ~/Applications/RedNight.app
```

`./build.sh` alone only builds into `build/`. `./build.sh --zip` also packages `build/RedNight.zip` for a release.

## Tips for using it at night

- **Turn the brightness down, not just the color.** How much light reaches your eyes matters as much as its color. With **Dim the backlight** on, the Brightness slider lowers the real backlight while the filter is on. The brightness keys still work too, and RedNight keeps whatever you choose.
- Turn on the **schedule** so it happens automatically, say an hour or two before bed.
- Dim, warm room lighting helps as much as the screen does.
- Keep expectations realistic: a filter reduces how much the screen affects your body clock, but it doesn't make late-night scrolling free. What you're doing on the screen matters too.

## How it works

RedNight changes each display's **gamma tables** (`CGSetDisplayTransferByTable`), the lookup tables the GPU applies to every pixel just before it goes to the panel. It reads each display's own tables, so your calibration is kept, then scales them:

```
red   = original × brightness
green = original × (1 − strength) × brightness
blue  = original × (1 − strength)² × brightness
```

At 100% strength, green and blue are multiplied by zero. Because this happens in the display pipeline, it affects everything on screen and needs no Screen Recording or Accessibility permissions. RedNight re-applies the tables every couple of seconds and after sleep or display changes, since macOS sometimes resets them.

On built-in and Apple displays, RedNight also lowers the **hardware backlight** through `DisplayServices`, a private macOS framework that apps like Lunar and MonitorControl also use. It remembers your brightness before dimming and restores it when the filter turns off or the app quits. If the app is ever killed while dimmed, it repairs the brightness on its next launch. If the framework isn't available, RedNight falls back to dimming with gamma only.

## Known limitations

- **Glow on black backgrounds.** LCD and mini-LED screens (such as the MacBook Pro XDR display) have a backlight that's always on. A little of it leaks through black pixels and around bright objects ("blooming"), and some shows at the edges. That light never goes through the color pipeline, so no software filter can turn it red. With **Dim the backlight** on, RedNight lowers the backlight itself, which reduces the glow along with everything else. OLED screens don't have this problem.
- **Backlight control uses a private Apple API**, so a future macOS update could break it. RedNight then falls back to dimming pixels only. Third-party external monitors always use pixel dimming.
- **Pure blue looks black** at 100% strength, because there's no red in it to show. Lower Red strength a little if something becomes unreadable.
- **Screenshots and recordings aren't red.** The filter is applied after screen capture happens.
- **Don't run it alongside f.lux** or other apps that also change gamma tables. They'll fight over the display. Night Shift is fine.
- Some displays connected through DisplayLink adapters, AirPlay, or Sidecar may not support gamma tables.

## Project layout

```
Sources/
  RedNightApp.swift      app entry point, menu bar item
  MenuView.swift         the menu UI
  SpectrumView.swift     the spectrum chart
  Spectrum.swift         display + melanopic spectrum model
  FilterModel.swift      state, schedule, fades, settings
  FilterMath.swift       settings → per-channel scale factors
  GammaController.swift  reads/writes the display gamma tables
  BacklightController.swift  hardware backlight (private DisplayServices API)
  HotKey.swift           global shortcut
scripts/
  make-icon.swift        generates the app icon
  screenshot.swift       renders docs/menu.png
```

## License

[MIT](LICENSE). Use it, fork it, and improve it.

*RedNight isn't a medical device and doesn't give medical advice.*
