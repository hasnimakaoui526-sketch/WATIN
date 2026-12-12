import assert from 'node:assert/strict';
import fs from 'node:fs';

const dashboard = fs.readFileSync('assets/html/admin.html', 'utf8');
const rules = fs.readFileSync('firestore.rules', 'utf8');
const packageJson = JSON.parse(fs.readFileSync('package.json', 'utf8'));

const jsxStart = '<script type="text/babel" data-type="module">';
const start = dashboard.indexOf(jsxStart);
assert.notEqual(start, -1, 'Owner dashboard JSX entry script must exist.');
const codeStart = start + jsxStart.length;
const codeEnd = dashboard.indexOf('</script>', codeStart);
assert.notEqual(codeEnd, -1, 'Owner dashboard JSX entry script must be closed.');
const jsx = dashboard.slice(codeStart, codeEnd);

const navIds = [...jsx.matchAll(/<NavItem\s+id="([^"]+)"/g)].map(match => match[1]);
const renderedTabs = new Set([...jsx.matchAll(/activeTab\s*===\s*'([^']+)'/g)].map(match => match[1]));
assert.ok(navIds.length >= 8, 'Expected the full owner-dashboard navigation.');
for (const id of navIds) {
  assert.ok(renderedTabs.has(id), `Navigation tab "${id}" has no matching content renderer.`);
}

assert.ok(jsx.includes('watchDashboardSnapshot'), 'Firestore listeners must report failures to the dashboard.');
assert.ok(jsx.includes('dashboardDataErrors'), 'Dashboard must expose data-loading errors visibly.');
assert.ok(jsx.includes("collection(db, 'support_chat', chatId, 'messages')"), 'Private-message collection path must match the chat client.');
assert.ok(jsx.includes("doc(db, 'support_chat', chatId, 'messages', String(docId))"), 'Private-message document path must match the chat client.');
assert.ok(jsx.includes('<DashboardRenderBoundary key={activeTab}>'), 'Each dashboard tab must have an independent render boundary.');
assert.ok(jsx.includes('<DashboardRenderBoundary key="app"><App /></DashboardRenderBoundary>'), 'The whole dashboard must have a root render boundary.');
assert.ok(jsx.includes('min-h-0 overflow-y-auto'), 'The phone dashboard content area must be allowed to scroll inside the flex layout.');

for (const collection of ['root_accounts', 'audit_logs', 'reports', 'room_states', 'room_games', 'support_chat']) {
  assert.ok(rules.includes(`match /${collection}/`) || (collection === 'support_chat' && rules.includes('match /support_chat/{convId}')), `Missing Firestore rule for ${collection}.`);
}
assert.ok(rules.includes("request.auth.uid == 'HcIZNCaUM7S4daO6lJl92TptVg33'"), 'Rules must use the trusted owner UID used by the app.');
assert.ok(packageJson.scripts?.['build:admin'], 'Admin dashboard build script is missing.');

console.log(`Owner dashboard verification passed: ${navIds.length} navigation tabs, render guards, Firebase paths, and Firestore rules.`);
