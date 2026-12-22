import react from '@vitejs/plugin-react'
import { defineConfig } from 'vite'

// https://vite.dev/config/
export default defineConfig({
  plugins: [react()],
  // `npm run api` serves the PHP endpoints during local development.
  server: { proxy: { '/api': 'http://localhost:8000' } },
})
