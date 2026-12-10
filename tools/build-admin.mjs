import fs from 'node:fs/promises';
import { build } from 'esbuild';

const htmlPath = 'assets/html/admin.html';
const html = await fs.readFile(htmlPath, 'utf8');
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

let output = html.slice(0, start) +
  '<script src="admin.bundle.js"></script>' +
  html.slice(end + '</script>'.length);

output = output
  .replace(/<script type="importmap">[\\s\\S]*?<\\/script>\\s*/m, '')
  .replace(/<script type="module">[\\s\\S]*?<\\/script>\\s*/m, '')
  .replace(/<script src="https:\\/\\/unpkg\\.com\\/babeljs\\/standalone\\/babel\\.min\\.js"><\\/script>\\s*/m, '')
  .replace(/<script src="https:\\/\\/unpkg\\.com\\/@babel\\/standalone\\/babel\\.min\\.js"><\\/script>\\s*/m, '')
  .replace(/<script src="https:\\/\\/cdn\\.tailwindcss\\.com"><\\/script>\\s*/m, '');

if (output.includes('text/babel') || output.includes('babel.min.js') || output.includes('type="importmap"')) {
  throw new Error('A runtime Babel/importmap dependency remains in admin.html.');
}
await fs.writeFile(htmlPath, output, 'utf8');
console.log('Built offline owner dashboard bundle and replaced runtime Babel/ESM loading.');
