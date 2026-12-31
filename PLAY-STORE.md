# Accentrix PMS app: Play Store release

Flutter 3.47.1, Dart 3.13.1, JDK 17. Version 1.0.3 (build 13). Android package: `com.accentrix.pms`.

## Before the first build

1. **Firebase file.** `android/app/google-services.json` is left out on purpose, and the build fails without it. Download it from the Firebase console (Project settings, Android app `com.accentrix.pms`). The project owner can give access. Don't commit it to a public repository.
2. **Signing key.** Release builds still use the temporary debug key, which Google Play refuses. Create an upload key, keep it and its passwords outside the project, and set it as `signingConfig` for `release` in `android/app/build.gradle.kts`: https://docs.flutter.dev/deployment/android#sign-the-app. The project owner should keep a safe copy of the key.

## Build

    flutter pub get
    flutter analyze
    flutter test
    flutter build appbundle --release --target-platform android-arm,android-arm64 --dart-define=PMS_API_URL=https://pms.45.129.87.201.nip.io/api/v1

Always pass `PMS_API_URL`: a release build stops with an error without it. A debug build without it is only a preview with sample data and no sign-in. In Android Studio, add the `--dart-define` part under Run, Edit Configurations, Additional run args; build release files with the command above. For iPhone, use `flutter build ipa --release` with the same `--dart-define`. The file is `build/app/outputs/bundle/release/app-release.aab`. For each upload, raise `version:` in `pubspec.yaml` and `appVersion` in `lib/api/client.dart` together; a test checks that they match.

`test/live_api.dart` and `test/screenshots.dart` are extra tools and are not part of `flutter test`. The first needs the backend running locally.

## N2N PMS, the second app

The same code also makes the N2N Solutions app: ID `com.n2nsolutions.pms`, name "N2N PMS", its own logo, colours and server. Use the settings file instead of `--dart-define`:

    flutter test --dart-define-from-file=brands/n2n.json
    flutter build appbundle --release --target-platform android-arm,android-arm64 --dart-define-from-file=brands/n2n.json

- Both apps are written to the same output file. Copy one away before building the other.
- Notifications are off until N2N has its own Firebase project. Then put its `google_app_id`, `gcm_defaultSenderId`, `google_api_key` and `project_id` as strings in `android/app/src/n2n/res/values/firebase.xml`.
- Android only for now. The iPhone project still has the Accentrix ID, name and icon.

## For the Play Console

- Privacy policy: https://pms.45.129.87.201.nip.io/privacy.html
- Account deletion is in the app: tap your initials at the top right, then "Delete my account". Play also asks for a web address where people can request it.
- Play's reviewers need a test login. Ask the project owner for one.
- The app asks for permission to send notifications and uses Firebase Cloud Messaging. Fill in the Data safety form accordingly.
- Start with the internal testing track.

## Good to know

- From 1.0.3 the app asks people to update: on Android with Google Play's own screen, on iPhone with a message that opens the App Store. It asks at every start, and once a day if the app stays open. It needs no server setting. On Android it works only for apps installed from Google Play. Test it with the internal testing track: install one build from Play, upload a higher one, then open the app.
- People who installed the app from a file must uninstall it once before installing it from Play, because the signing key changes.
- The server address is temporary. A permanent web address is better before a public release, because the address is built into the app.
- Keep both `android-arm` and `android-arm64` in the build command. Without `android-arm`, Google Play tells people with 32-bit Android, such as the Galaxy A13, that their device is not compatible. The iPhone app has never been built or tested. For its notifications, see `ios/PUSH-SETUP.md`; `ios/Runner/GoogleService-Info.plist` is left out on purpose and The project owner can give it.
