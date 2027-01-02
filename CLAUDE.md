# Raza

Internal meeting app for a small team: at most 3 people, up to about an hour. Web only.
See README.md for commands and layout.

## Decisions

- Address: raza.huzaifakhan.com, on cPanel shared hosting (static files and PHP 8+, no Node.js server).
- LiveKit Cloud free plan carries video, audio, screen share and cursor data.
- No database and no user accounts. A meeting is a long random link.
- Creating a meeting needs a shared team password. Joining needs only the link and a name, and someone in the call who lets the person in (see Version 1).
- Email invites are sent by PHP from an address on our own domain (set in config.php).
- The GitHub repo is public. Every push to main deploys: GitHub Actions uploads `dist/` to cPanel over encrypted FTP (.github/workflows/deploy.yml).
- Secrets never go in the repo or the browser bundle.

## Version 1

- Create and join by link, with a camera and mic check
- Camera, mic, one screen share at a time, chat, email invites
- The shared screen is sent as a sharp copy (up to 4 Mbps) and a half-size one for slow viewers. The numbers were measured; do not change them without `app/e2e/speed.cjs` (`src/screenQuality.ts`)
- Named, coloured cursors on the shared screen only, positioned relative to the video picture
- Click to ping, cursors fade when idle, presenter can turn them off
- Presenter sees cursors in the app tab or a floating preview, not over other apps
- With the optional Chrome extension (`extension/`), cursors are drawn on the page itself when sharing a Chrome tab or Chrome window. They are then part of the video, so viewers' apps stop drawing them there (presenter attribute `overlay` holds that area). It is in the Chrome Web Store, and a push to main with a higher version in its manifest sends it there for review (`chrome-store.yml`, `store/LISTING.md`), but its store texts are pasted by hand; people without it get a pop-up before joining (`ExtensionDialog.tsx`; “Not now” hides it for a week) and a link while sharing. Raza notices when it gets installed, without a refresh
- When the entire screen is shared, the extension draws on the Chrome window in use, because no other window can cover that one. In another app, viewers' apps draw the cursors again and the presenter has the floating preview (`follow` in `extension/background.js`). New in extension 1.4.0
- The extension also shows short notices on the tab the person is looking at: joined, left, presenting, new message from whom, connection lost, and the countdown with Stay and Leave. Viewers can see them on a shared page, so never what a message says (`useNotices.ts`). New in extension 1.4.0
- The extension's toolbar button is what the Windows app's island is there: duration, people with their connection, who presents, the last message (not while sharing), microphone, camera, cursors, stop sharing, open, leave with a second press, and Stay or Leave when alone. The icon is red during a call and shows new messages, “off” when muted, or the minutes. Alt+M mutes (`useToolbar.ts`, `extension/raza-page.js`, `extension/popup.js`). Since extension 1.5.0; before, it had fewer controls
- During a call, the browser tab has a red icon and says “In a meeting”, without the extension too (`useCallIcon.ts`)
- People watching can show the shared screen in full screen, sideways on phones. iPhones only allow real full screen for plain videos, so there it fills the page and turns the picture itself (`useFullScreen.ts`)
- Each name shows a signal icon (weak, normal, strong) and the person's download speed. Browsers do not reveal it, so everyone times a small download every minute (`connection.ts`)
- The meeting's duration counts from when the first person joined and is the same for everyone (`useStarted.ts`)
- Short sounds when someone else joins, leaves or writes, with the Windows app's files. The menu next to the microphone turns them off (`useSounds.ts`)
- Pictures and files up to 10 MB in the chat: paperclip, paste, and on the website also dropping them anywhere. They go straight to the people in the call (LiveKit byte streams) and are stored nowhere. Only common picture types are shown, everything else is only saved, because a page opened from a file could act in Raza's name (`chatFiles.ts`, `useChat.ts`; `app/lib/chat_files.dart`, `chat_sync.dart`)
- Who joins later gets the earlier messages from someone in the call, and the files from someone who still has them. Small pictures come by themselves, other files when asked for. No sound or notice for these. Apps older than January 2027 do not answer, then the next person is asked
- Someone who is muted can hold Space to talk, except while typing or when a button was reached with the keyboard (`useHoldToTalk.ts`, `_onSpace` in `app/lib/call.dart`)
- The speaker can be chosen before joining and next to the microphone, also for Raza's own sounds. Hidden in Safari, which cannot play a call on another speaker. Devices chosen during a call are remembered (`choices.ts`, `DeviceButton.tsx`)
- Who has only the link waits until anyone in the call presses “Let in” (no admin). Nobody asks when the meeting is empty, when they made it, came by email invite, or were let in less than 12 hours ago: those have a signed pass, kept on the device. In the invite's link it is behind a `#`, and never in a copied link. No database: the server asks LiveKit who is there and sends the question to the call, and the answer waits in a small temporary file (`join.php`, `admit.php`, `passes.ts`, `useDoor.ts`; `app/lib/door.dart`). Windows apps up to 1.0.82 cannot wait, so they still come in directly: set `OLD_APPS_MAY_JOIN` in `join.php` to false once nobody uses them
- That someone wants to join shows like a new message, with “Let in”, for 10 seconds. After that they are in the People panel, with a number on its button, until someone answers. The panel also lists who is in the call. In the app's island it is the same, and the waiting person is under the mouse there (`useDoor.ts`, `PeoplePanel.tsx`; `app/lib/door.dart`, `people.dart`, `island.dart`). On phones, “Add people” moves into the panel
- The camera is off when joining
- The last 8 people someone invited are suggested the next time, with a button to remove each. They are kept on that device only (`recentEmails.ts`, `app/lib/recent_emails.dart`)
- The home page lists the last 5 meetings of this device (when, how long, who was there), to join again, name, pin or remove. Pinned ones stay. For 10 minutes after a call, also after a crash, it offers to rejoin. The camera and microphone check always comes first (`recentMeetings.ts`, `followMeeting.ts`, `app/lib/recent_meetings.dart`)
- On Windows, the page before joining has “Open in the app” (`raza://m/…`, `OpenInApp.tsx`). A website cannot find out whether the app is installed
- Someone who is alone for 3 minutes is asked to stay or leave, and leaves by itself 30 seconds later (`AloneDialog.tsx`, `app/lib/alone.dart`)
- Phones and tablets join in the browser: one finger points, two fingers zoom the shared screen. iPhones can share their own screen from iOS 27 on. Android browsers do not allow it (checked December 2026), so the button is hidden there
- Look: colours and shapes follow qlu.ai (dark violet, orange accent, frosted glass, pills, Inter), with Raza's own name, logo and wording. The colours are variables at the top of `src/index.css`

## Windows app (`app/`)

- Flutter, so it can become a mobile app later. Windows only for now. The website stays as it is
- Uses the website's API, cursor messages and attributes: app and website users share a call. Change both when one changes (`src/pointing.ts`, `src/media.ts`)
- Cursors are native windows over the whole shared monitor, left out of the video (`cursor_overlay.cpp`). If Windows can't leave them out, the app sets `overlay` to the whole picture
- It sends one copy of the screen, no faster than the slowest viewer's shared speed: two copies often started badly on Windows (`screen_quality.dart`). If WebRTC's first guess of the upload speed is too low, the app has it measured again (`upload_speed.dart`)
- While it is minimized or behind another app during a call, a small dark “island” at the top of the screen shows the microphone, time, people and who presents. It opens under the mouse, with everyone, the last message and buttons, and grows for a few seconds when something happens. It can be dragged along the top and turned off. While sharing, viewers do not see it; if Windows can't leave it out of the video, it hides (`island.dart` decides, `island_view.dart` is its look, `offscreen.dart` draws that into a picture because Flutter draws nothing while minimized, `island.cpp` is the window)
- Ctrl+Alt+M mutes from any app during a call (`RegisterHotKey` in `flutter_window.cpp`; the buttons only mention it if no other app uses it). The menu next to the microphone also has the speaker and short sounds for people joining, leaving and messages (`sound.cpp`, `sounds/`), which play on the chosen speaker
- Meeting links open the app: `raza://` links in both versions, and in the Store version also the website's links in other apps, but not in browsers (`AppxManifest.xml`, `public/windows-app-web-link`). There is only one Raza window: opening Raza again passes the link to it (`one_window.cpp`). During a call it asks before leaving
- It has what the website has: same look, camera, chat, watching and pointing at others' screens, full screen, invites, new meetings, speed and duration
- GitHub Actions builds it and tests real calls on Windows (`windows.yml`). From main it then publishes a GitHub release with the installer (Inno Setup, no administrator rights). Each time the app opens, and after a call, it looks for a newer version and asks to update (`updates.dart`, `update_dialog.dart`). The installer's version gets it from the release; the Store's version asks Windows, because Microsoft may still be reviewing the release, and Windows installs it from inside the app (`InstallStoreUpdate` in `flutter_window.cpp`; if that fails, the Store page opens through `launchUrl`, because explorer.exe opened Documents instead). An icon in the corner, except during a call, checks when pressed and becomes an Update button. It is unsigned. The website's home page links to the Microsoft Store, and to the installer for people whose Store does not work, except on phones
- The same release has `raza-store.msix` for the Microsoft Store (`app/windows/store`, `store/WINDOWS.md`). The Store signs and updates that one. Its manifest has firewall rules, because Windows otherwise asks again after each update. In the Store since 25 December 2026 (https://apps.microsoft.com/detail/9P3VDC75N1V5). After each release, `store.yml` sends the new version there (`store/WINDOWS.md`). The first automatic upload was version 1.0.54 on 27 December 2026

Not in version 1: recording, transcripts, calendar, remote control, desktop or mobile apps.

## Build order

1. Call and cursors, tested locally
2. Deploy and try a real 3-person call
3. Invites, chat and polish
