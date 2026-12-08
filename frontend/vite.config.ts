import { fileURLToPath, URL } from "node:url";
import react from "@vitejs/plugin-react";
import { defineConfig } from "vitest/config";
import { VitePWA } from "vite-plugin-pwa";

export default defineConfig({
  resolve: { alias: { "@": fileURLToPath(new URL("./src", import.meta.url)) } },
  plugins: [
    react(),
    VitePWA({
      registerType: "autoUpdate",
      includeAssets: ["icon.svg"],
      manifest: {
        name: "BIGI — Business Intelligence",
        short_name: "BIGI",
        description: "Privates intelligentes ERP der BIGI SRL",
        lang: "de",
        start_url: "/",
        display: "standalone",
        orientation: "any",
        background_color: "#14110F",
        theme_color: "#14110F",
        icons: [
          { src: "icon.svg", sizes: "any", type: "image/svg+xml", purpose: "any" },
          { src: "icon-maskable.svg", sizes: "any", type: "image/svg+xml", purpose: "maskable" },
        ],
      },
      workbox: {
        // Nur die App-Hülle. Geschäftsdaten und API-Aufrufe werden nie auf dem Gerät zwischengespeichert.
        navigateFallback: "/index.html",
        runtimeCaching: [],
      },
    }),
  ],
  test: { environment: "node" },
});
