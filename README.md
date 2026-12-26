# Motion Play

Control a character on Android TV with your body. A phone camera tracks your pose and streams it to the TV.

| Folder | What | Stack |
|---|---|---|
| `phone/` | Pose tracking app | Kotlin, CameraX, MediaPipe Pose Landmarker |
| `tv/` | Avatar app for Android TV | Godot 4 |

## Phone app

The first prototype draws the detected skeleton over the camera preview and shows:

- **Camera**: frames per second delivered by the camera
- **Pose**: pose results per second and inference latency
- **Send**: rate at which poses would be sent to the TV (fixed at 30 Hz, no transport yet)
- **Model**: active model (`full` or `lite`) and delegate (`GPU` or `CPU`)

It uses the lite model on GPU (on device its 3D landmarks drive the avatar better than the full model's) and falls back to CPU if the GPU fails.

### Build and install

The pose models are downloaded automatically during the build.

**Android Studio:** open the `phone/` folder, connect the phone with USB debugging enabled and press Run.

**Command line:**

```sh
cd phone
./gradlew installDebug
```

**Without a computer:** every push builds the app in GitHub Actions and publishes it as a GitHub release (`phone-v0.1.<run>`). Builds from `main` are full releases, other branches are prereleases. The newest 5 `main` releases and the newest 10 prereleases are kept, so branch builds never remove the last `main` build.

- **Obtainium** (recommended): add `https://github.com/Jryolsn/motion-play` with prereleases included and a read-only GitHub token (the repo is private). It notifies about and installs new builds.
- **Browser:** the latest `main` build is always at https://github.com/Jryolsn/motion-play/releases/latest/download/motion-play-phone.apk (sign in to GitHub first).

Published builds are release builds (not debuggable). Local `./gradlew installDebug` builds are a separate app, `com.motionplay.phone.dev` ("Motion Play dev"), that installs next to the published one.

### Release signing

CI signs published phone and TV builds with the release key from the repository secrets `RELEASE_KEYSTORE_B64`, `RELEASE_KEYSTORE_PASSWORD` and `RELEASE_KEY_ALIAS`. While they are not set, CI falls back to the shared debug key in `phone/app/debug.keystore` (with a warning in the build log), which anyone with read access to the repo can use. To switch, once, on a computer:

```sh
keytool -genkeypair -v -keystore motion-play-release.p12 -storetype PKCS12 \
  -alias motionplay -keyalg RSA -keysize 4096 -validity 10000
base64 < motion-play-release.p12 | gh secret set RELEASE_KEYSTORE_B64 -R Jryolsn/motion-play
gh secret set RELEASE_KEYSTORE_PASSWORD -R Jryolsn/motion-play   # the password you chose
gh secret set RELEASE_KEY_ALIAS -R Jryolsn/motion-play -b motionplay
```

Keep the `.p12` file and its password backed up outside the repo: without them no one can update the installed apps. The first build with the new key cannot install over the old one, so uninstall both apps once on each device (this clears records and the saved TV address). Never use the old debug key for published builds again if the repo is made public.

### Tips

- Place the phone 2–3 m away so your whole body is in view.
- The back camera usually gives better tracking than the front camera.

## TV app

A Godot 4 project that shows a 3D avatar and moves it from the phone's live poses (UDP, found by a broadcast beacon). Without a phone it plays a built-in recording (`tv/recordings/sample.mpose`, made by `tv/tools/make_sample_recording.py`). The packet format is in [docs/pose-protocol.md](docs/pose-protocol.md).

- `scripts/pose_retargeter.gd` turns landmarks into bone rotations: torso and head get a full orientation, arms and legs are aimed at the next joint.
- `scripts/one_euro_filter.gd` smooths jitter without adding much lag.
- The avatar is the mannequin from Quaternius' Universal Animation Library (CC0). It is not stored in git: run `tv/tools/fetch_assets.sh` before opening the project in Godot 4.7. The retargeter also maps VRoid (VRM) bone names.

Every push that touches `tv/` builds and tests the app in GitHub Actions and publishes `motion-play-tv.apk` as release `tv-v0.1.<run>`, the same way as the phone app.

### Playing

1. Start the TV app, then the phone app on the same Wi-Fi. The phone finds the TV by itself.
2. Place the phone as its "Where to put the phone" guide says; the hint at the top says when it looks right.
3. On the remote: left/right switches game (free play, Härma posen, Fånga stjärnorna, Hoppa över stockarna), OK restarts and recenters, up/down hides the info text.

Making a new game: [docs/game-template.md](docs/game-template.md).

### Two apps from one repo in Obtainium

Both apps are released from this repo, so each needs a filter in Obtainium (app settings → "Filter release titles by regular expression"):

- Phone app: `^Phone app`
- TV app: `^TV app`
