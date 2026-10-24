# Motion Play

Control a character on Android TV with your body. A phone camera tracks your pose and streams it to the TV.

| Folder | What | Stack |
|---|---|---|
| `phone/` | Pose tracking app | Kotlin, CameraX, MediaPipe Pose Landmarker |
| `tv/` | Avatar app (planned) | Godot 4, godot-vrm |

## Phone app

The first prototype draws the detected skeleton over the camera preview and shows:

- **Camera**: frames per second delivered by the camera
- **Pose**: pose results per second and inference latency
- **Send**: rate at which poses would be sent to the TV (fixed at 30 Hz, no transport yet)
- **Model**: active model (`full` or `lite`) and delegate (`GPU` or `CPU`)

It starts with the full model on GPU, falls back to CPU if the GPU fails, and switches to the lite model when the phone cannot keep up.

### Build and install

The pose models are downloaded automatically during the build.

**Android Studio:** open the `phone/` folder, connect the phone with USB debugging enabled and press Run.

**Command line:**

```sh
cd phone
./gradlew installDebug
```

**Without a computer:** every push builds the app in GitHub Actions and publishes it to the `phone-latest` prerelease. Open this link in the phone's browser (signed in to GitHub, since the repo is private) and install the APK:

https://github.com/Jryolsn/motion-play/releases/download/phone-latest/motion-play-phone.apk

All builds share the debug key in `phone/app/debug.keystore`, so a new build installs over the old one. Local builds use version code 1, so install them with `adb install -r -d` when a CI build is already on the phone.

### Tips

- Place the phone 2–3 m away so your whole body is in view.
- The back camera usually gives better tracking than the front camera.
