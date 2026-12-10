import fs from 'node:fs/promises';
import { build } from 'esbuild';

const htmlPath = 'assets/html/admin.html';
let html = await fs.readFile(htmlPath, 'utf8');
const opening = '<script type="text/babel" data-type="module">';
const start = html.indexOf(opening);
if (start < 0) throw new Error('Owner dashboard JSX entry script was not found.');
const codeStart = start + opening.length;
const end = html.indexOf('</script>', codeStart);
if (end < 0) throw new Error('Owner dashboard JSX entry script is not closed.');

const jsx = html.slice(codeStart, end);
await build({
  stdin: {
    contents: jsx,
    resolveDir: process.cwd(),
    sourcefile: 'admin-dashboard.jsx',
    loader: 'jsx'
  },
  bundle: true,
  platform: 'browser',
  format: 'iife',
  target: ['chrome90'],
  jsx: 'transform',
  jsxFactory: 'React.createElement',
  jsxFragment: 'React.Fragment',
  treeShaking: true,
  minify: true,
  outfile: 'assets/html/admin.bundle.js',
  legalComments: 'none'
});

html = html.slice(0, start) +
  '<script src="admin.bundle.js"></script>' +
  html.slice(end + '</script>'.length);

function removeScriptByOpening(source, scriptOpening) {
  const scriptStart = source.indexOf(scriptOpening);
  if (scriptStart < 0) return source;
  const scriptEnd = source.indexOf('</script>', scriptStart);
  if (scriptEnd < 0) throw new Error('Unclosed script block: ' + scriptOpening);
  return source.slice(0, scriptStart) + source.slice(scriptEnd + '</script>'.length);
}

html = removeScriptByOpening(html, '<script type="importmap">');
html = removeScriptByOpening(html, '<script type="module">');
html = html.replace('    <script src="https://cdn.tailwindcss.com"></script>', '');
html = html.replace('    <script src="https://unpkg.com/@babel/standalone/babel.min.js"></script>', '');

const fontLink = '    <link href="https://fonts.googleapis.com/css2?family=Cairo:wght@400;600;700;800;900&display=swap" rel="stylesheet">';
if (html.includes(fontLink) && !html.includes('href="admin.css"')) {
  html = html.replace(fontLink, fontLink + '\n    <link href="admin.css" rel="stylesheet">');
}

if (html.includes('text/babel') || html.includes('babel.min.js') || html.includes('type="importmap"')) {
  throw new Error('A runtime Babel/importmap dependency remains in admin.html.');
}
await fs.writeFile(htmlPath, html, 'utf8');
console.log('Built offline owner dashboard bundle and local Tailwind CSS.');
