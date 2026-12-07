# Sideon

Sideon is an iPhone launch monitor. The phone sits side-on to the target line, films the ball at impact, and estimates ball speed, launch angle, and carry in yards.

It is a camera and a flight model. It is not a radar. Spin is estimated from the club you pick. Left and right is only a hint. Treat the carry as a useful estimate, usually within about 5–10% when the picture is good, and worse when it is not.

Gary’s units: yards and miles per hour for the golf numbers. Temperature is Celsius, and the phone-to-ball distance is in metres.

## What a shot reports

| Number | Where it comes from |
| --- | --- |
| Ball speed | How far the ball moves, in metres, across the first frames after it leaves, divided by time |
| Launch angle | The slope of that same track. Image up is world up |
| Direction | Only if the ball grows or shrinks, which means it is moving toward or away from the phone. Often unresolved |
| Spin | A stock number for the selected club, nudged if the strike is faster or higher than typical. **Not measured** |
| Club speed | Ball speed divided by a typical centre-strike smash factor. **Not measured.** The clubhead is not tracked |
| Carry, apex, descent, roll | A drag-and-lift flight model using that speed, launch, estimated spin, and the air you set |

Confidence is about the camera fit (how many frames, how fast, how straight the track is). It is capped under 100%. The flight model adds its own error on top, which the confidence number does not remove.

## Accuracy

A single side-on camera can see speed and vertical launch. It cannot see spin, and it barely sees the ball’s movement toward the lens.

Expect roughly **5–10% error on carry** when:

- the phone is on a tripod and is not moved after calibration
- the ball is a clear circle, ideally at least 14 pixels across in the analysed frame
- the clip is 120 or 240 frames per second
- the ball stays in frame for a few frames after impact
- you told Sideon the right club, so the spin estimate is in the right band

It will be worse indoors in poor light, if the ball is a speck, if 240 fps only catches one or two frames, or if the slow-motion file reports the wrong frame rate.

The flight model is checked against a well-known driver: **167 mph, 10.9° launch, 2700 rpm**, at 20°C, sea level, 50% humidity, no wind. That shot must carry **270–280 yards**. In this model it lands in the mid-270s, with an apex a little above 30 yards and a descent around 39°. A 7-iron-like strike and a pitching-wedge-like strike are checked more loosely so the shape of the model stays sane. Higher altitude and a tailwind add carry. Colder air and a headwind take it away. None of that is a measurement of your ball.

## How to film

1. Tripod, side-on to the target line, lens about level with the ball, zoom at 1×.
2. About 2–3 metres away. Close enough that the ball is a real circle, far enough that the first flight stays in the picture.
3. Leave space in front of the ball. The useful part is the first few frames after it leaves.
4. A white ball on a dark mat is the easy case.
5. Calibrate, then do not touch the phone. The scale is the ball’s 42.67 mm diameter, or a mark of known length in the same plane (an alignment stick works).
6. Tell Sideon which way the ball leaves the picture (left or right as you look at the screen). The on-screen arrow should point that way.
7. Arm, let the ball sit still, then swing. If the automatic trigger misses, use **Analyse buffer**.

The phone side (left or right of the target) only affects the direction hint.

## Project layout

```
Package.swift                  Swift package. This is the part `swift test` builds.
Sources/GolfLaunchCore/        Physics, calibration, blob tracking, Kalman filter, launch fit.
Tests/GolfLaunchCoreTests/     Reference carries and synthetic tracking. No Apple frameworks.
Sideon/                        SwiftUI app: camera, video import, history, plots.
Sideon.xcodeproj               iOS 17 app. Links the local package. Shared scheme for CI.
.github/workflows/ci.yml       Linux tests, simulator build, optional unsigned IPA.
codemagic.yaml                 Simulator checks, and a TestFlight workflow.
ci_scripts/ci_post_clone.sh    Xcode Cloud runs `swift test` before the archive.
```

The iOS app is a thin shell. Detection runs on plain grayscale buffers. `GolfLaunchCore` does not import UIKit, AVFoundation, Vision, or SwiftData, so the maths run on Linux.

## Run the tests without a Mac

Install Swift 5.9 or newer. On Windows, use [swift.org/install](https://www.swift.org/install). Then, in this folder:

```bash
swift test
```

You should see the package tests pass, including the 270–280 yard driver check. No Xcode and no iPhone required.

## Put it on an iPhone without a Mac

You need an Apple ID. TestFlight needs the paid Apple Developer Program (the enrolment page works in a browser). A free Apple ID can sideload, and those builds expire after 7 days.

The bundle id is `app.sideon.monitor`. Change `PRODUCT_BUNDLE_IDENTIFIER` in `Sideon.xcodeproj` if you want a different one, and use that same id everywhere below.

### Codemagic → TestFlight (the path that stays on Windows)

1. Push this repository to GitHub, GitLab, or Bitbucket.
2. Enrol in the Apple Developer Program and sign in at [App Store Connect](https://appstoreconnect.apple.com) in a browser.
3. Identifiers: register `app.sideon.monitor`.
4. Apps: create an app named Sideon with that bundle id. Any SKU is fine.
5. Users and Access → Integrations → App Store Connect API. Generate a key with Admin access and download the `.p8` once.
6. Sign in at [codemagic.io](https://codemagic.io), add this repository, and let it read `codemagic.yaml`.
7. Team settings → Integrations. Add the App Store Connect key and name the integration exactly **Sideon App Store Connect** (or edit that name in `codemagic.yaml`).
8. On the application, open iOS code signing, choose automatic signing, and let Codemagic create the distribution certificate and profile. This does not need a Mac.
9. Run **Tests and simulator build** once, to see `swift test` and the Xcode build go green.
10. Push a tag such as `v1.0.0`, or start **Sideon TestFlight** by hand. The IPA is uploaded to TestFlight.
11. On the iPhone, install Apple’s TestFlight app, accept the build, and open Sideon.

The first build can sit in processing for a while. Internal testers (you) can install as soon as processing finishes.

### GitHub Actions → Sideloadly

The workflow in `.github/workflows/ci.yml` runs the Linux tests and a simulator build on every push. It does not need secrets.

To make an IPA you can install from Windows:

1. Download the unsigned IPA. No GitHub sign-in is required:
   https://github.com/gazpoll10-spec/Sideon-/releases/download/latest/Sideon-unsigned.ipa
2. A push to `main`, or Actions → CI → Run workflow, rebuilds that same file and replaces the `latest` release.
3. Install [Sideloadly](https://sideloadly.io) on Windows. Plug in the iPhone, trust the computer, and sign in with an Apple ID.
4. Drop the IPA into Sideloadly and start. Sideloadly re-signs it.
5. On the iPhone: Settings → General → VPN & Device Management → trust the developer certificate.
6. With a free Apple ID, repeat this within 7 days or the app stops opening. A paid developer account lasts longer. TestFlight is the less fiddly option once you have the paid account.

If Sideloadly rejects the IPA, use the Codemagic TestFlight build instead. That one is signed with a real distribution certificate.

### Xcode Cloud

The repository is ready for Xcode Cloud: the Sideon scheme is shared, and `ci_scripts/ci_post_clone.sh` runs `swift test` before the archive.

Connecting the GitHub repository is done in App Store Connect → Xcode Cloud, and the first connection is still easiest from Xcode on any Mac (a borrowed one is enough). After that, workflows and TestFlight distribution are managed in the browser. Codemagic does not need that one-time Mac step.

## Build on a Mac

Xcode 16 or later.

1. Open `Sideon.xcodeproj`. The local package `GolfLaunchCore` should resolve from this folder. If it does not: File → Add Package Dependencies → Add Local → select this folder, and add the `GolfLaunchCore` product to the Sideon target.
2. Select the Sideon target → Signing & Capabilities → set your Team. The bundle id is `app.sideon.monitor`.
3. Run on a physical iPhone. The Simulator will build, but it has no useful high-speed camera. Use **Analyse a video** there, or **Check the flight model** under Settings.
4. `swift test` from this folder runs the same tests Xcode Cloud runs.

## Screens

- **Shots** — latest carry, per-club averages, history. Swipe or use the detail screen to delete.
- **Setup** — placement, club, temperature, altitude, humidity, wind, fairway, which way the ball leaves the frame.
- **Capture** — 240 fps if the phone has it, otherwise 120. Exposure and focus lock, with a short shutter (1/4000 s when the sensor allows) so the ball is less of a smear. Tap the ball to scale from its diameter, or mark a known length. Arm, or analyse the rolling buffer.
- **Video** — pick a slow-motion clip, scrub to a frame where the ball is still, set 120 or 240 if the file’s timestamps are the slowed-down playback clock, then analyse.
- **Model check** — type a speed and a launch and see the same flight model. Nothing is saved. The 167 mph / 10.9° driver case is the sanity check.

Shots are stored on the phone with SwiftData. Nothing is uploaded.

## Flight model, briefly

The ball is a point mass: gravity, quadratic drag, and Magnus lift from backspin. Drag rises gently as the ball slows. Spin decays only a few percent over a drive. Roll after landing is a fairway guess from landing speed, descent, spin, and soft / normal / firm. It is not a measured run-out.

Coefficients sit in the published range for a dimpled ball (drag coefficient near 0.21 and lift coefficient near 0.14 at a driver’s spin parameter) and were chosen so the reference drive above carries in the mid-270s. There is no sidespin, so a shot does not curve. Offline distance is just carry × sin(direction), and only when a direction was resolved.

Air density uses temperature, altitude, and humidity. Moist air is slightly lighter. Wind is along the target line. Positive wind is a tailwind.

## Limitations

- One camera, side-on. Speed and vertical launch are the real measurements.
- Spin is an estimate. A mishit with the wrong spin will carry the wrong distance even when the camera fit is excellent.
- Horizontal direction is weak. If it says “Not resolved”, that is the honest result.
- Club speed is implied from a smash factor. A toe strike will not match it.
- The tracker wants a bright round ball against a still background. A moving phone, a busy pattern, or the clubhead covering the ball will drop frames and lower the confidence.
- 240 fps formats are often 720p or 1080p. The ball can cross the frame in a handful of frames. That is enough for a fit, and it is also why the phone must not be too close to the plane of the shot without enough view downrange.
- Imported slow-motion videos sometimes store a 30 fps playback timeline. The video screen lets you force 120 or 240. If a speed looks about eight times too small, that is the first thing to change.
- This repository’s tests were run with `swift test` on Linux. The Xcode project was not compiled here, and the camera path has not been run on a device. The first session on an iPhone should confirm that the on-screen arrow matches the way the ball leaves the picture, and that a known shot (a driver you already know the speed of, or the model-check numbers) is in the right neighbourhood.
