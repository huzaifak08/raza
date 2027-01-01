# Raza (راځه)

"Raza" means "come" in Pashto. A small web meeting app where everyone can point
at the shared screen with their own named cursor.

Status: calls, screen sharing, cursors, chat and email invites work.

## Commands

- `npm install`: install dependencies
- `npm run dev`: run locally
- `npm run api`: run the PHP endpoints locally, in a second terminal next to `npm run dev`. Needs PHP and a filled-in `config.php` in the project folder.
- `npm run build`: build into `dist/`, which is what gets uploaded to cPanel

## Layout

- `public/speed.bin`: random data that the app downloads to measure each person's speed (`src/connection.ts`).
- `src/`: React app. `SharedScreen.tsx` and `pointing.ts` hold the cursors, `Call.tsx` the rest of the meeting.
- `public/api/`: PHP endpoints, copied into `dist/api/` by the build. `create.php` makes a meeting link, `join.php` lets people into the call, `admit.php` is for letting in someone who waits, `invite.php` emails the link, `health.php` checks the setup.
- `public/.htaccess`: routes meeting links to the React app
- `config.example.php`: template for the server config, which lives outside the web folder
- `extension/`: optional Chrome extension that draws cursors on the shared Chrome page. It is not part of the website build.
- `app/`: app for Windows, made with Flutter. See `app/README.md`. It is not part of the website build.

## Chrome extension

Only people who share need it. Viewers need nothing. It works when sharing a Chrome tab or a
Chrome window, and on Chrome pages when sharing the entire screen. Over other apps, cursors stay in
Raza's small floating window.

Install it from the
[Chrome Web Store](https://chromewebstore.google.com/detail/raza-cursors/iafbhjebeaoohdefmlcconhoidiefjmn).

To try changes, remove that one, open `chrome://extensions`, turn on **Developer mode**, click
**Load unpacked** and choose the `extension` folder. After a change, press the reload arrow on its card.

To publish an update, raise the version in `extension/manifest.json` and push to main. GitHub sends it to
the Chrome Web Store (`store/LISTING.md`). Remove the unpacked copy before installing the
one from the store.

It can access all pages because Chrome has to let it draw on whichever tab is shared. While you
share a tab, it gives open tabs a random label so Raza can recognise the shared one. When you share
a window, it shows a tiny colour code in two corners of the page for a moment instead, also after the
window is resized. It does not read page contents or send anything anywhere except to the Raza tab.
