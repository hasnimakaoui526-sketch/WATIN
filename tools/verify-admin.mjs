import assert from 'node:assert/strict';
import fs from 'node:fs';
import { transform } from 'esbuild';

const dashboard = fs.readFileSync('assets/html/admin.html', 'utf8');
const indexPage = fs.readFileSync('assets/html/index.html', 'utf8');
const nativeHost = fs.readFileSync('lib/main.dart', 'utf8');
const rules = fs.readFileSync('firestore.rules', 'utf8');
const packageJson = JSON.parse(fs.readFileSync('package.json', 'utf8'));

const jsxStart = '<script type="text/babel" data-type="module">';
const start = dashboard.indexOf(jsxStart);
assert.notEqual(start, -1, 'Owner dashboard JSX entry script must exist.');
const codeStart = start + jsxStart.length;
const codeEnd = dashboard.indexOf('</script>', codeStart);
assert.notEqual(codeEnd, -1, 'Owner dashboard JSX entry script must be closed.');
const jsx = dashboard.slice(codeStart, codeEnd);

// Compile the main mobile app's embedded JSX as part of verification so top-bar
// navigation edits cannot ship with a runtime Babel syntax error.
const mainJsxOpening = '<script type="text/babel" data-type="module">';
const mainScriptStart = indexPage.indexOf(mainJsxOpening);
assert.notEqual(mainScriptStart, -1, 'Main app JSX entry script must exist.');
const mainCodeStart = mainScriptStart + mainJsxOpening.length;
const mainScriptEnd = indexPage.indexOf('</script>', mainCodeStart);
assert.notEqual(mainScriptEnd, -1, 'Main app JSX entry script must be closed.');
const mainJsx = indexPage.slice(mainCodeStart, mainScriptEnd);
await transform(mainJsx, { loader: 'jsx', target: 'chrome90' });
await transform(jsx, { loader: 'jsx', target: 'chrome90' });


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

const roomsTabStart = jsx.indexOf("{activeTab === 'rooms'");
const rootsTabStart = jsx.indexOf("{activeTab === 'roots'", roomsTabStart);
assert.ok(roomsTabStart >= 0 && rootsTabStart > roomsTabStart, 'The room-management tab source must be present.');
const roomsTabSource = jsx.slice(roomsTabStart, rootsTabStart);
assert.ok(!roomsTabSource.includes('<div key={section.id} className="bg-slate-50/50'), 'The orphaned hidden section template must not reference an out-of-scope section variable.');
assert.ok(!roomsTabSource.includes('لا توجد أقسام أو غرف حالياً'), 'The obsolete duplicate section renderer must be removed.');

assert.ok(indexPage.includes('const loadOwnerProfile = async (authUser) =>'), 'The owner profile loader must restore persisted profile data.');
assert.ok(indexPage.includes("rankTitle: 'مالك التطبيق'"), 'The owner rank title must be fixed and independent from the editable display name.');
assert.ok(indexPage.includes("if (key === 'name' && !normalizedValue)"), 'Profile-name updates must reject blank names.');
assert.ok(indexPage.includes('تعذر حفظ الاسم: انشر قواعد Firestore المحدثة أولاً'), 'Profile-name write failures must report the Firestore rules requirement.');
assert.ok(indexPage.includes('liveProfileUser.rankTitle === \'مالك التطبيق\''), 'The owner rank must appear in the profile.');
assert.ok(rules.includes('allow read, write: if isAppAdmin();'), 'Owner-only fallback rules must cover all legacy dashboard collections.');

for (const collection of ['root_accounts', 'audit_logs', 'reports', 'room_states', 'room_games', 'support_chat']) {
  assert.ok(rules.includes(`match /${collection}/`) || (collection === 'support_chat' && rules.includes('match /support_chat/{convId}')), `Missing Firestore rule for ${collection}.`);
}
assert.ok(rules.includes("request.auth.uid == 'HcIZNCaUM7S4daO6lJl92TptVg33'"), 'Rules must use the trusted owner UID used by the app.');
assert.ok(packageJson.scripts?.['build:admin'], 'Admin dashboard build script is missing.');

// The owner dashboard has one entry point: a compact icon in the main top bar.
assert.ok(indexPage.includes('aria-label="فتح لوحة المالك"'), 'The compact owner icon must be in the main top bar.');
assert.ok(indexPage.includes("user?.id === OWNER_AUTH_UID"), 'The owner icon must require the verified owner account.');
assert.ok(!indexPage.includes('لوحة التحكم (Admin)'), 'The old dashboard entry must not remain in the settings screen.');
assert.equal((indexPage.match(/NativeOpenAdmin/g) || []).length, 1, 'The main app must not auto-open the owner dashboard from login or session restore.');
const restoreBlockStart = indexPage.indexOf('const restoreOwnerSession = async');
const restoreBlockEnd = indexPage.indexOf('}, [isReady]);', restoreBlockStart);
assert.ok(restoreBlockStart >= 0 && restoreBlockEnd > restoreBlockStart, 'Owner session restore block is missing.');
assert.ok(!indexPage.slice(restoreBlockStart, restoreBlockEnd).includes('NativeOpenAdmin'), 'Restoring the owner session must not auto-open the dashboard.');

const authInitStart = dashboard.indexOf('const initAuth = async');
const authInitEnd = dashboard.indexOf('// --- 🚀 جلب البيانات', authInitStart);
assert.ok(authInitStart >= 0 && authInitEnd > authInitStart, 'Dashboard owner-auth initialization is missing.');
assert.ok(!dashboard.slice(authInitStart, authInitEnd).includes('signInAnonymously'), 'The owner dashboard must not create a guest session instead of using the persisted owner session.');
assert.ok(dashboard.includes("firebaseUser?.uid !== OWNER_AUTH_UID"), 'The full-screen dashboard must be restricted to the verified owner UID.');
assert.ok(dashboard.includes('لا يوجد تسجيل دخول أو كلمة مرور إضافية هنا'), 'The owner screen must explicitly use the existing session without a second password.');
assert.ok(!dashboard.includes('signInAnonymously'), 'The owner dashboard must not create anonymous sessions under any condition.');
assert.ok(dashboard.includes("bridge.postMessage('close')"), 'The owner dashboard must provide a return-to-app action.');

assert.ok(nativeHost.includes("currentUser?.uid != _ownerAuthUid"), 'Android must independently reject non-owner dashboard navigation.');
assert.ok(nativeHost.includes("if (message == 'close')"), 'Android must support returning from the owner dashboard to the app.');
assert.ok(nativeHost.includes("if (_isAdminPage)"), 'Android Back must return to the app when the owner dashboard is open.');
assert.ok(nativeHost.includes("await FirebaseAuth.instance.authStateChanges().first"), 'The native bridge must wait for Firebase Auth session restoration before owner dashboard access.');
assert.ok(nativeHost.includes("await currentUser!.getIdToken(true)"), 'The owner dashboard must refresh the owner ID token before Firestore listeners start.');
assert.ok(nativeHost.includes("await ownerSession!.getIdToken()"), 'Native dashboard Firestore requests must verify the restored owner session before each operation.');

console.log(`Owner dashboard verification passed: ${navIds.length} dashboard tabs, owner-only top-bar entry, session-only access, safe return navigation, render guards, Firebase paths, and Firestore rules.`);
