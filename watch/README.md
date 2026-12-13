# Carrier for Apple Watch

A minimal companion to Carrier: read your Primary inbox and send quick replies from your wrist.

## What it does

- **Inbox.** The latest 15 conversations in Primary for each signed-in account, merged and newest first. Unread conversations have a blue dot. Pull down, or tap ↻, to refresh; it also refreshes when you raise your wrist after a minute away.
- **Reading.** Tap a conversation to read it. Messages show as plain text (HTML mail is converted), with quoted history hidden behind `•••`. Opening an unread conversation marks it read, as it does in Carrier.
- **Quick replies.** Tap **Reply**, then pick a canned reply or tap the text field to dictate, scribble or type. A confirmation screen shows the text and the recipient; nothing is sent until you tap **Send**.
  - Replies go to the latest sender who isn't you (or to the people you wrote to, if only you wrote), honour Reply-To, and stay in the same Gmail conversation (`In-Reply-To`, `References`, `threadId`). It's a *Reply*, not *Reply all*.
  - Replies are sent from the account's main address as plain text, with no signature.
  - Edit the canned list in **Settings › Quick replies** (swipe left to delete; *Restore defaults* brings back the originals).
- **Accounts.** Sign in with one or more Google accounts in **Settings**. Removing an account from the watch deletes its saved sign-in from the watch only; it does not sign you out of Carrier on the iPad or Mac.

## How it works

Carrier itself is a Tauri app (web UI + Rust), so there's no native iOS code to share with a watch target. The watch app is a separate native SwiftUI app that does what `src/lib/mail/auth.ts` and `gmail.ts` do:

- **Sign-in** uses the same Google app registration (the iOS OAuth client ID in `.env`), the same OAuth + PKCE flow, and Google's sign-in page in the system web sheet (`ASWebAuthenticationSession`). Refresh tokens are kept in the watch's Keychain.
- **Gmail** calls go straight from the watch to the Gmail API: `threads.list` (Inbox minus Social and Promotions, matching Carrier's default tabs), `threads.get`, `threads.modify` (mark read) and `messages.send`.

### Without your iPhone

After setup, checking and sending need no iPhone. Nothing goes through an iPhone app: the refresh token is in the watch's own Keychain, and the watch refreshes its access token, loads mail and sends replies itself. Sign-in happens on the watch too.

The watch still needs a network connection. With the iPhone nearby, watchOS uses the phone's connection; without it, the watch needs its own Wi-Fi (a network it has joined before) or cellular on a cellular model. With neither, the app says there's no connection.

```
watch/
  project.yml              XcodeGen spec (the .xcodeproj is generated)
  Config.xcconfig          build settings; your values go in Local.xcconfig
  App/                     SwiftUI app: inbox, conversation, reply, settings
  CarrierWatchCore/        Swift package: OAuth, Gmail client, MIME parsing and building
    Tests/                 unit tests (swift test, runs on a Mac)
```

## Setup

You need a Mac with Xcode 15 or newer and the watchOS platform installed.

1. Install XcodeGen and generate the project:

   ```bash
   brew install xcodegen
   cd watch
   xcodegen generate
   ```

2. Create `watch/Local.xcconfig` with Carrier's Google app ID and your signing team. If the repo's `.env` is already set up:

   ```bash
   sed -n 's/^VITE_GOOGLE_CLIENT_ID=/GOOGLE_CLIENT_ID = /p' ../.env > Local.xcconfig
   echo "APPLE_DEVELOPMENT_TEAM = YOURTEAMID" >> Local.xcconfig
   ```

   See `Local.xcconfig.example`. The bundle ID defaults to `app.carrier.mail.watchkitapp`; override it with `WATCH_BUNDLE_ID` if you need to.

3. Open `CarrierWatch.xcodeproj`, choose the **CarrierWatch** scheme and your watch (or a watch simulator), and run.

Run the core tests with `swift test --package-path watch/CarrierWatchCore`. `watch/ci/watch.yml` is a GitHub Actions workflow that runs them and builds the app for the simulator; move it into `.github/workflows/` to turn it on.

## Things to check on a real watch

- **Google sign-in on the watch screen.** The sign-in page opens on the watch itself. Apple supports `ASWebAuthenticationSession` on watchOS, but whether Google's sign-in page completes on a watch, rather than stopping at a cookie or "unsupported browser" message, has to be tried on a device. If it doesn't work, the fallback is a one-time hand-off: sign in on an iPhone build of Carrier, which sends the account's refresh token to the watch once over WatchConnectivity (this needs a small native plugin in the Tauri app). The watch would save it in its Keychain, and everything after that would run on the watch alone, as it does now.
- **Bundle ID.** Google's iOS client is registered for `app.carrier.mail`. Token requests don't usually check the bundle ID, but if Google refuses the sign-in, add a second iOS client in the Google Cloud console for `app.carrier.mail.watchkitapp` and put its ID in `Local.xcconfig`.
- **Unverified-app notice.** Personal accounts see Google's one-time "hasn't verified this app" notice on the watch too, as described in the main README.

## Not included

Notifications (Carrier has no push server), complications, archive/delete, compose, attachments, and Carrier's per-account Inbox tab setting (the watch always uses Gmail's default tabs).
