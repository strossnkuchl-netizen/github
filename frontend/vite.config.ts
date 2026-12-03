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
        description: "ERP intelligente privato di BIGI SRL",
        lang: "it",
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
        // App shell only. Business data and API calls are never cached on the device.
        navigateFallback: "/index.html",
        runtimeCaching: [],
      },
    }),
  ],
  test: { environment: "node" },
});
