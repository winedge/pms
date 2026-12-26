# iPhone notifications: account setup

The app code and Xcode project are ready. These steps need the owner's accounts. Do them in this order.

1. **Apple Developer** (paid account): register the app ID `com.accentrix.accentrixPms` with Push Notifications switched on. Under Keys, create an APNs key and download the `.p8` file. It can be downloaded only once; keep it safe and out of this project and chat.
2. **Firebase**, project `accentrix-pms`: add an Apple app with the bundle ID `com.accentrix.accentrixPms`. In Project settings, Cloud Messaging, upload the `.p8` key with its key ID and the Apple team ID.
3. Download `GoogleService-Info.plist` from Firebase and save it as `ios/Runner/GoogleService-Info.plist`. It is already listed in the Xcode project, so the iPhone build fails without it. Don't commit it to a public repository.
4. **Mac:** open `ios/Runner.xcworkspace` in Xcode, choose the team under Signing & Capabilities, and check that Push Notifications is listed.
5. Test on a real iPhone: app open, in the background and closed; tapping a notification opens its record.

Do step 2 before anyone signs in on an iPhone. Without the Apple key the server cannot deliver to iPhones and keeps retrying for a day, which can repeat the notification on that person's other devices.
