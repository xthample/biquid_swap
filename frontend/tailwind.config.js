/** @type {import('tailwindcss').Config} */
export default {
  content: ['./index.html', './src/**/*.{js,jsx}'],
  theme: {
    extend: {
      colors: {
        biq: {
          bg:      '#070B14',
          panel:   '#0D1420',
          border:  '#1A2440',
          accent:  '#00D4FF',
          orange:  '#F7931A',
          green:   '#00FF94',
          red:     '#FF3B3B',
          muted:   '#4A5568',
          text:    '#CBD5E0',
        }
      },
      fontFamily: {
        display: ['"Syne"', 'sans-serif'],
        body:    ['"IBM Plex Sans"', 'sans-serif'],
        mono:    ['"IBM Plex Mono"', 'monospace'],
      },
    },
  },
  plugins: [],
};
