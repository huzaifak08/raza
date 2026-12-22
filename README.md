# Raza (راځه)

"Raza" means "come" in Pashto. A small web meeting app where everyone can point
at the shared screen with their own named cursor.

Status: calls, screen sharing and cursors work. Chat and email invites are not built yet.

## Commands

- `npm install`: install dependencies
- `npm run dev`: run locally
- `npm run api`: run the PHP endpoints locally, in a second terminal next to `npm run dev`. Needs PHP and a filled-in `config.php` in the project folder.
- `npm run build`: build into `dist/`, which is what gets uploaded to cPanel

## Layout

- `src/`: React app. `SharedScreen.tsx` and `pointing.ts` hold the cursors, `Call.tsx` the rest of the meeting.
- `public/api/`: PHP endpoints, copied into `dist/api/` by the build. `create.php` makes a meeting link, `join.php` lets people into the call, `health.php` checks the setup.
- `public/.htaccess`: routes meeting links to the React app
- `config.example.php`: template for the server config, which lives outside the web folder
