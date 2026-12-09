<h1 align="center">
  <img src="src/Media.xcassets/AppIcon.appiconset/icon.png" width="110"/>
  <br>
  Mouselock
</h1>

<p align="center">
  <a href="https://github.com/mxrlkn/mouselock/releases/latest">
    <img src="https://img.shields.io/github/v/release/mxrlkn/mouselock"/>
  </a>
  <br>
  Lock mouse cursor to a centered area of the screen for MacOS.
  <br>
  <img src="screenshot.png"/>
</p>


## Why?

In League of Legends (and potentially other games), the cursor is not locked properly in borderless mode. This app tries to fix that.


## Requirements

Requires MacOS 12.0 or later.


## Modes

- **Clamp (default):** reads the real cursor position and only moves it back when it leaves the lock area. It never adds or subtracts mouse movement, so the cursor does not drift or push back against you. It locks to the game's window (falling back to the main display), so it works with several monitors and the cursor can no longer escape to a neighbouring screen.
- **Legacy:** the original algorithm, which re-applies mouse deltas after each warp. Kept for comparison. With several monitors it can drift, fight your movement near the edges, or let the cursor escape to another screen.

Clamp mode asks for **Accessibility** permission (System Settings → Privacy & Security → Accessibility → enable Mouselock). With it, Mouselock sees mouse events before macOS applies them: a fast flick can no longer carry the cursor onto another monitor, and a click at that moment still goes to the game instead of activating another app. Without the permission it still works, but only corrects the cursor after it has moved. After updating the app you may need to switch the permission off and on again.

The lock area is set with Width/Height, centered on the game window. Use a value slightly smaller than your screen (e.g. `2550 × 1430` on a 2560 × 1440 display) to keep the cursor a few pixels away from the edges.


## Debug log

If the cursor still misbehaves, turn on **Write mouse log (CSV)**, play until it happens, and attach the newest file from `~/Library/Logs/Mouselock/` (button **Open log folder**) to an issue, together with the time it happened. The last 5 logs are kept.


## Tips

- Get [LinearMouse](https://linearmouse.org) to remove mouse acceleration.
- Enable [MetalBetaTest](https://www.reddit.com/r/LeaguePBE/comments/jgzjg1/mac_on_metal_beta_testing) for League of Legends to get better performance.