module.exports = {
  // The build script extracts JSX into admin.bundle.js before Tailwind runs.
  content: ['./assets/html/admin.html', './assets/html/admin.bundle.js'],
  theme: { extend: {} },
  plugins: []
};
