/** BIGI-Luxury-Business-Palette — Farben kommen aus CSS-Variablen (hell/dunkel). */
const v = (name) => `rgb(var(--${name}) / <alpha-value>)`;

/** @type {import('tailwindcss').Config} */
export default {
  content: ["./index.html", "./src/**/*.{ts,tsx}"],
  darkMode: ["class"],
  theme: {
    extend: {
      colors: {
        bg: v("bg"),
        surface: v("surface"),
        raised: v("raised"),
        line: v("line"),
        ink: v("ink"),
        muted: v("muted"),
        gold: v("gold"),
        copper: v("copper"),
        ivory: v("ivory"),
        gigis: v("gigis"),
        ok: v("ok"),
        danger: v("danger"),
        info: v("info"),
      },
      fontFamily: {
        display: ['"Cormorant Garamond"', "Georgia", "serif"],
        sans: ["Inter", "system-ui", "-apple-system", "Segoe UI", "sans-serif"],
      },
      borderRadius: { xl: "14px" },
    },
  },
  plugins: [],
};
