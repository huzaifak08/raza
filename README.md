# Raza (راځه)

"Raza" means "come" in Pashto. A small web meeting app where everyone can point
at the shared screen with their own named cursor.

Status: starter only. No meeting features yet.

## Commands

- `npm install`: install dependencies
- `npm run dev`: run locally
- `npm run build`: build into `dist/`, which is what gets uploaded to cPanel

## Layout

- `src/`: React app
- `public/api/`: PHP endpoints, copied into `dist/api/` by the build. The local dev server does not run PHP.
- `public/.htaccess`: routes meeting links to the React app
- `config.example.php`: template for the server config, which lives outside the web folder
