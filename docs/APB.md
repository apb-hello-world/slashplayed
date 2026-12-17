# Slashplayed APB

This personal fork adds a virtual gamepad, optional WolkaraRoue mobile interface for Forever on iOS, and notifications for changes in [upstream Slashplayed](https://github.com/paulstraw/slashplayed). Blizzard does not support this setup. Use it at your own account risk.

## First session

1. Open the locally built Slashplayed Companion on your Mac. Follow the setup assistant, keep LocalDevVPN installed, and select Forever. A free team needs two available App IDs and one free app slot. Keep the same team and bundle prefix across upgrades.
2. On Wi-Fi, open Slashplayed on your phone. Tap Forever on the phone to choose the optional mobile interface. If you launch through the Mac first, use the phone's Settings → Touch Controls · Forever to enable it before the next session.
3. Tap the gamepad at the top of the game to enable or disable automatic controls, customize them or open chat. Select Customize Layout to change opacity, button sizes, haptics and placement. In Settings → Touch Controls · Forever, choose Full gamepad for A/B/X/Y, shoulders, triggers and D-pad. APB.2 starts with this layout even if APB.1 hid those buttons. Previous positions and sizes are retained. Choose Sticks and jump only to opt back into the compact layout. The same choice is pinned at the top of Customize Layout as Full gamepad or Sticks + jump. The preview shows the same buttons as gameplay. The compact layout uses Space for Jump. The full pad follows the game’s bindings.
4. Tap an empty wheel slot to assign a spell. Drag a spell to spin the wheel. Type `/mobile` outside combat to adjust the interface. Mobile UI settings are per character. F12 opens WolkaraRoue's selected chat channel while the add-on is active.
5. Connect a physical controller during gameplay to hide the virtual gamepad. Disconnect it to bring back automatic controls. The spell wheels stay available. Typing suspends virtual input. With automatic virtual controls on, the iPhone launcher sets GamePadEnable to 1 on each Forever launch. Turn off **Enable WoW gamepad input at launch** to leave this setting alone. Changing touch controls mid-session does not rewrite a running game’s settings. If controls register but don't work as expected, check WoW's gamepad setting and bindings.

Turning off the mobile UI takes effect on the next Forever start. APB manages only an unchanged copy it installed. If a different copy already exists, back it up and move it out of the AddOns folder before enabling the bundled one. Keep the WTF folder for character settings. Other game flavors and visionOS don't get the mobile controls.

## Trackpad and paired bumpers in APB.5

Tap the controller icon → **Trackpad**. Slide on the square at right to move the mouse. Lift and reposition your thumb to keep moving. Use **Left** or **Right** at the bottom left to click. To move a window in Blizzard Edit Mode, point at its handle, hold Left, slide your other thumb on the square, then release Left. The mouse icon → **Return to Gamepad** brings the pad back. The launcher has a Trackpad speed slider under Touch Controls · Forever. APB leaves Blizzard’s action bars and saved layouts alone.

On the full gamepad, tap LB and RB together twice. Start each pair within 180 ms of each other, lift both thumbs between pairs and finish the second pair within 480 ms of the first. Purple links indicate that both bumpers are held. Move the camera stick vertically for zoom with the default bindings. Tap either bumper to release both. Taps go to WoW immediately, so the first pair can also trigger the assigned actions. Dragging to aim cancels recognition. Disable this shortcut under Triggers and bumpers.

During Forever, Slashplayed asks iOS to defer edge gestures and leaves the home indicator available. iOS handles the final gesture decision.

## Performance and thermals in APB.7

Open **Settings → Performance & thermals · Forever** on the iPhone. Each profile remembers its own limits. Start with Performance, Intelligent mode on, and Show FPS, cap, scale and heat on. To let Slashplayed change graphics while playing, enable **Live quality control** before launching the game. This experimental feature ships separately from WolkaraRoue and is off by default.

| Profile | Preferred FPS | Display | WoW render scale |
| --- | ---: | ---: | ---: |
| Performance | 40–60 | 2× | 40–65% |
| Balanced | 40 | 2× | 40–50% |
| Battery saver | 30 | 1× | 40–80% |

Tap the gamepad icon → **Performance & Thermals** during play. The panel shows the rate of Metal presentation requests, iOS thermal state, requested FPS cap and, when connected, WoW’s reported render scale ceiling. Blizzard can internally render below that ceiling. The display does not report the exact internal pixel count. When **Use my settings** is selected the panel only monitors performance.

- The overlay switch, native FPS limiter and intelligent controller respond immediately. Limits persist in the selected profile. WoW’s launch FPS ceiling still applies. Restart Forever to raise it, change display scale, install or remove the add-on, or fully synchronize dynamic resolution and its minimum.
- Intelligent mode requests WoW’s built-in target FPS and dynamic render scale at launch. With live quality connected, sustained warmth, high heat or missed frame targets first lower the 3D ceiling in five-point steps. Once quality reaches the floor or live changes are unavailable, the native limiter steps down by 5 FPS toward the preferred floor. Critical heat overrides it with a 20 FPS target. Sustained cool, steady performance restores FPS first, then quality. Actual FPS can be lower. iOS thermal protections remain active.
- **Live quality control** installs Slashplayed Controls. Leave **F15** (decrease) and **F20** (increase) free in WoW and other add-ons. After login, both SPKeyboard and Slashplayed Controls must be enabled. SPKeyboard reports status using its existing checksummed strip. The shim requests one step at a time using these function keys. Combat, keyboard focus, held keyboard modifiers or detected key bindings pause requests. An unconfirmed step disables further requests until relaunch. If the panel reports a missing add-on, check both add-ons and the launcher setting. Keep live control off if these keys have another use. This feature needs in-world testing on each client build.
- Use **Use my settings** and relaunch to restore saved graphics values. APB manages useMaxFPS, maxFPS, renderScale, useTargetFPS, targetFPS, DynamicRenderScaleMin and DynamicRenderScale. Changes made to those values while managed can be overwritten. Existing APB.5 backups are extended. Reset Game Settings discards the backup. The display override lasts for the game process and respects an explicit developer SP_SCALE.

### Checking for a live graphics change

On APB.7 the first overlay line shows measured FPS, the requested Slashplayed cap and the thermal state. **30 FPS · Cap 55 · Warm** means Slashplayed is requesting a ceiling of 55 while measuring 30. It does not establish why the game is delivering fewer frames.

The second line reads WoW’s renderScale setting through SPKeyboard. **Scale ≤65%** means 65% is the upper limit for dynamic scaling. **Scale 65%** means dynamic scaling is off. **Scale —** means there is no recent reading. The value is independent of the quality the native controller would like to request.

| Indicator | Meaning |
| --- | --- |
| Ready | The add-on is reporting and available. No change confirmed yet. |
| →60% | Slashplayed requested 60% and is waiting for confirmation. |
| Live ✓2 | Two requests have been confirmed this session. Open Performance & Thermals for the last before and after values. |
| Add-on off / Waiting | Live control is disabled or no recent control report arrived. Check the launcher setting and both add-ons. |
| Combat / Typing / Modifier / Loading | The add-on has paused quality changes. |
| F15 bound / F20 bound | A required key has another binding. |
| No reply | A requested change was not confirmed within two seconds. Further requests stop until relaunch. |

To check the connection, start with the Performance defaults and wait for Ready at 65% outside combat. In Performance & Thermals, lower Max scale once to 60%. Look for Live ✓1 and a confirmed 65% → 60% in the panel. Restore Max scale afterward. With the default limits, continuous Warm readings normally trigger a step after ten active samples. An already-lower ceiling, blocked requests or a missing add-on can change that behavior.

## Clicking a thumbstick

Double-tap near the center of either stick. Hold the second tap to keep the click down while steering. A moving first touch is ignored for click recognition. Open **Controller Settings** from the gamepad menu to see Native or tap a fallback to cycle keys. The launcher also offers **Touch Controls · Forever → Thumbstick double-tap**. The iPhone Duo simulator exposes neither optional stick button. The default fallbacks are F13 for L3 and F14 for R3. Bind them to actions in WoW, choose other unused keys, or choose Off. APB never assigns an action or replaces your WoW bindings.

## Joystick targeting in APB.4

In **Full gamepad**, tap RB to send a normal bumper press. To aim, press RB and slide in the desired direction without lifting. A translucent stick appears at the original touch point after 5 points of movement. Your thumb can leave the button. Return to the center to stop steering while holding RB. Lift to release RB and the right stick. WoW decides what to target according to your bindings.

Open **Settings → Touch Controls · Forever → Triggers and bumpers** in the iPhone launcher. Each shoulder can use Normal, Sticky or Joystick targeting. New installs use sticky LT and RT, normal LB and joystick RB. APB.3 preferences you explicitly saved take priority until you select another mode. If RB still behaves as a regular button, choose Joystick targeting and relaunch Forever.

Joystick sensitivity ranges from 50% to 200%. Start at 100% and increase it if you want shorter drags. Near a screen edge, full deflection needs less travel. The first targeting drag controls the right stick until released. The left stick remains available for movement. A separately held right stick resumes when targeting ends.

## Sticky triggers

Use Full gamepad. Tap RT, lift your thumb, then press X. RT turns blue and stays down until you release X. Tap LT and RT in sequence to use both together. Face buttons and D-pad directions consume the armed triggers when the last action lifts. Moving, looking around and targeting with LB or RB leave them armed.

- Hold a trigger for at least 0.3 seconds or use it while touching an action for normal momentary input.
- Double-tap within 0.32 seconds to lock a trigger across actions. An amber lock marks it. Tap a locked trigger once to clear it. To cancel a single blue tap, tap again after the double-tap window.
- Open the controller menu to clear all modifiers. Typing, leaving the app or switching to a physical controller also clears them.
- In the iPhone launcher, open Settings → Touch Controls · Forever → Triggers and bumpers. Choose Sticky for any shoulder you want to arm. You can also disable locking, automatic release or modifier haptics. The in-game Haptics setting controls all feedback. Relaunch Forever after changing launcher settings.

The touch layer sends controller inputs directly. WoW determines what each combination does. WolkaraRoue is optional.

## Updates and builds

Both launchers use the public GitHub API without tokens. A daily check runs when active. A failed request keeps cached results and can retry after an hour. Settings → Upstream Updates shows the latest official release and the number of commits since the incorporated upstream SHA. Check Now bypasses the timer. No update installs automatically. The official Sparkle feed is disabled, and the upstream Release workflow is disabled on this fork.

Build on Apple Silicon with the [upstream build prerequisites](../CONTRIBUTING.md). Add LuaJIT and an iOS simulator runtime for APB tests. With Homebrew rustup, include `$(brew --prefix rustup)/bin` in PATH. After building idevice, spapple and the font as documented upstream, run

```sh
apps/companion/build.sh
apps/companion/test.sh
addon/test/test.sh
SP_GUEST_REFS=none apps/client/guesttest/build.sh mac
scripts/test-mobile.sh
scripts/test-apb-core.sh
scripts/test-apb.sh
scripts/test-apb.sh --self-test-input
scripts/check-tree.sh
```

Use `scripts/test-apb-core.sh --live` for a separate GitHub connectivity check. The simulator defaults to iPhone Duo. Override with SIMULATOR. Tests simulate physical-controller connections. Confirm in-world movement, simultaneous camera and casting, combat wheel rotation, chat, typing and actual Bluetooth handoff on hardware before treating a build as device-tested.

## Maintaining the fork

Fetch upstream with `git fetch upstream`. Review `git log --oneline HEAD..upstream/main`, merge upstream/main on a clean checkout, then set UpstreamSnapshot.base in the shared UpstreamSnapshot.swift to the exact incorporated SHA. Update version and the APB suffix there while retaining numeric bundle versions. Recheck that the official updater stays inactive. Run the checks above, build the app, and push tested commits to origin/main. Avoid upstream release tags. To roll back, rebuild a known-good revision and reinstall from its companion with the original signing identity and bundle prefix. Keep a backup of WTF and Interface before changing builds.

The adaptation is based on [WolkaraForever 1843b13](https://github.com/pookee/wolkaraforever/tree/1843b131216352b883a14c5b7ca76b022dc9b69c). The [gamepad](../shims/appkit/apb/LICENSE) and [mobile add-on](../addon/WolkaraRoue/LICENSE) retain MIT notices. The original runtime and game assets are not part of this port.
