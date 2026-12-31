<div align="center">

<img src="App/Assets.xcassets/AppIcon.appiconset/AppIcon.png" width="112" alt="">

# Drift

**Find out what you really do all day. Say it out loud, on an island.**

[![CI](https://github.com/caleblemos/drift/actions/workflows/ci.yml/badge.svg)](https://github.com/caleblemos/drift/actions/workflows/ci.yml)
&nbsp;iOS 26 · Swift · MIT

<img src="docs/drift.gif" width="300" alt="An island through a day: work builds a hut, a lighthouse and a boat, the horizon stays level as the phone tilts, the tide comes in at dusk and goes out at night">

</div>

## The goal

**Close the gap between the day you think you had and the day you had.**

Ask someone how much they really work and they'll give you a number. It's usually a guess. Drift gets you the real one. You make your guess first. Then, for seven days, your iPhone asks what you just did every 20 minutes, and you tell it in one sentence. On day 8 it puts the two numbers side by side.

It's built on three ideas:

1. **It has to be easier than lying.** Nobody keeps up a time sheet. You talk for ten seconds, and your own Mac turns it into categories, projects and hours.
2. **It has to cost something to ignore.** Skip a check-in and the scrolling apps you picked are locked until you answer.
3. **It has to be worth looking at.** Good days build an island. Wasted hours wash up on it.

It isn't there to fill every minute with work. Rest counts as rest, and dinner with friends counts as life. *Drift* is only the time you didn't mean to spend.

The idea is from [this reel](https://www.instagram.com/reel/Dhgp32oRR6z/) by @markbuildsbrands.

## How a week goes

| | |
|---|---|
| **Before you start** | Say how many hours a day you think you work. Pick your waking hours and the apps that eat your time. |
| **Days 1 to 7** | Every 20 minutes (or 15, 30 or 60): "What have you done since 10:40?" Say it, and get on with your day. |
| **Any time** | See your real hours, what you drift to and when, your longest stretch of focus, and what your phone says you left out. |
| **Day 8** | The reveal: what you claimed, what it was, and where the rest went. Keep going if you like. |

## What it does

- **The island is the timer.** The water rises toward each check-in and goes out when you answer.
- **Ignore it and the tide takes your apps.** Five minutes late, the apps you picked lock until you say something.
- **Your days build it.** Fifteen hours of real work puts up a hut. Ninety minutes of focus lights a lighthouse. Every hour you drift washes up a bottle.
- **You talk, it sorts.** "Onboarding for ten minutes, then I scrolled reels" becomes two timed activities. If you're too vague, it asks one question back.
- **Your phone keeps you honest.** Drift can read your Screen Time: every app, day by day and hour by hour, and the scrolling you didn't mention, right under what you said you were doing.
- **An island in the Dynamic Island**, and on the Lock Screen, but only when a check-in has waited a minute for you. The rest of the time it stays out of your way. Also Siri, Shortcuts and the Action button.
- **Day 8 is the reveal:** what you claimed, what it was, what the tide took, and a poster to share.
- **Your sky is its sky.** Real weather, real sunrise and sunset, a different photograph for each. Rain rings on the water, the wind moves the waves and the palms, and the fire is lit after dark.
- **The horizon stays level when you tilt the phone.** No reason. It's nice.

![Now by day and night, a check-in, the tide in, the numbers](docs/screens.png)

| In the Dynamic Island | On the Lock Screen |
|---|---|
| <img src="docs/dynamic-island.png" width="380" alt="What did you do? The island, a countdown to the lock and a Talk button in the Dynamic Island"> | <img src="docs/lock-screen.png" width="380" alt="A check-in waiting for an answer on the Lock Screen"> |

## Run it

You need a Mac with macOS 26, Xcode 26, an iPhone on iOS 26, [XcodeGen](https://github.com/yonaskolb/XcodeGen) and [Claude Code](https://claude.com/claude-code) signed in.

```sh
git clone https://github.com/caleblemos/drift && cd drift
brew install xcodegen
cp Local.example.xcconfig Local.xcconfig   # then put in your own app ID and team
scripts/install-mac.sh                     # the sorter, runs at login
scripts/install-phone.sh                   # builds, installs and pairs the iPhone (unlock it first)
```

Just looking? `scripts/sim.sh now stats reveal1` builds it for the simulator with a made-up week and saves pictures to `.build/shots`. It needs no account, phone or Claude.

**Screen Time** is off until you allow it. Turn on Settings > Screen Time > Share Across Devices on the iPhone and the Mac, then run `driftd screentime` and follow the two steps.

**Locking apps needs a paid Apple Developer team**, because it uses Screen Time's Family Controls. Sign in under Xcode > Settings > Accounts first. Without that, the script installs everything except the lock and says so.

If Xcode says the Metal toolchain is missing, run `xcodebuild -downloadComponent MetalToolchain` once.

To work in Xcode: `DRIFT_LOCK=NO xcodegen generate && open Drift.xcodeproj` (or `YES` with the lock).

## Where your words go

1. **Phone.** Speech becomes text on the iPhone. The sound never leaves it, and every answer is saved there first.
2. **Your Mac.** `driftd` receives the text over TLS, with a key the two share once at pairing. Away from home it can use Tailscale. If the Mac is out of reach, answers wait on the phone.
3. **Claude.** `driftd` runs the `claude` command on your Mac with no tools and no settings, so the text goes to Anthropic under your own account. Haiku sorts, Sonnet writes the read-outs.

**Screen Time, if you turn it on.** iOS doesn't let any app export Screen Time, but macOS keeps a copy of what your iPhone shares through iCloud. `drift-screentime`, a small program separate from `driftd`, reads which app was in front and when. It is the only part with Full Disk Access; it opens no connection and quits after each look. The history then goes to your phone over the same link, and the apps used during a check-in are given to Claude with your answer. Apple doesn't document these files, so a macOS update could break this part.

**Weather.** With your OK, the phone sends its location, rounded to about 10 km, to [Open-Meteo](https://open-meteo.com) for the weather and the sun's times. Say no and the island goes by the clock.

There is no Drift server and no analytics. The stats are worked out on the phone. Which apps you lock is known only to iOS. The poster shows totals, never what you said.

Your data is in `~/Library/Application Support/Drift`: a SQLite file and one readable page a day. `driftd report` prints today and `driftd report week` the last seven days.

## How it fits together

| | |
|---|---|
| `Kit/Sources/DriftKit` | Shared by both sides: model, storage, link, sorting rules, stats, the tide and what builds the island |
| `Kit/Sources/driftd` | The Mac service |
| `Kit/Sources/drift-screentime` | The Screen Time reader |
| `App/Sources` | The iPhone app, SwiftUI. `Island.swift` is the scene, `Water.metal` moves the sea in the photographs |
| `App/Extensions` | The Live Activity, and three small extensions for the lock |
| `art`, `scripts/make-art.swift` | Source art, made with ChatGPT's image model, and the script that bakes it |

```sh
swift test --package-path Kit    # rules, stats, storage, link
scripts/ui-test.sh               # fresh install to sorted answer in the simulator, with real Claude
scripts/live-test.sh             # real Claude on made-up answers, in a throwaway folder
```

Good to know:

- iOS can wake the lock late when the app is closed. Drift books one wake-up for each deadline and up to 16 more through the day as a backstop.
- iOS holds 64 reminders per app, so a day has at most 60 check-ins.
- A day runs from 4 AM to 4 AM. Answers from before day 1 are a trial and stay out of the stats.
- The simulator has no speech engine and can't lock apps. Check both on a real phone.

## Make it yours

Ideas that would fit: more things for the island, Apple Watch check-ins, a different model for the sorting (it is one file, `Claude.swift`). See [CONTRIBUTING.md](CONTRIBUTING.md).

## Thanks

The layout of Apple's app history files comes from [ccl-segb](https://github.com/cclgroupltd/ccl-segb) and [nichtlegacy/screentime](https://github.com/nichtlegacy/screentime).

[MIT](LICENSE)
