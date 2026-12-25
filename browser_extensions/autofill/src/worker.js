importScripts('site.js', 'profile.js');

let pending;
let nextFieldPrompt = 0;

function finish(request, text = '—', title = chrome.runtime.getManifest().action.default_title) {
  if (pending !== request) return;
  pending = undefined;
  clearTimeout(request.timer);
  request.page?.disconnect();
  request.host?.disconnect();
  chrome.action.setBadgeText({ text, tabId: request.tab.id }).catch(() => {});
  chrome.action.setTitle({ tabId: request.tab.id, title }).catch(() => {});
}

// Refusing a request in AuthPass and losing the connection look the same
// here. Open the setup page only if AuthPass does not confirm the pairing.
async function unanswered(request) {
  if (pending !== request) return;
  finish(request, '!', 'AuthPass did not fill this page. Open AuthPass, then try again');
  try {
    const { codes } = await pairingStatus(await profileStore());
    if (request.step !== 'code' || codes === true || pending) return;
    // AuthPass 1.10.0 fills logins, but refuses to answer this step.
    notice = 'old-app';
    chrome.action.setTitle({ tabId: request.tab.id, title: 'Update AuthPass to fill one-time codes' }).catch(() => {});
  } catch {
    if (pending) return;
  }
  await chrome.runtime.openOptionsPage();
}

function siteFor(tab) {
  if (!tab?.active || tab.incognito || tab.pendingUrl || tab.status !== 'complete') return;
  return eligibleOrigin(tab.url);
}

// Chrome owns the list of grants. Never persist URLs from browsing or
// turn an activeTab gesture into continuing permission.
const scriptId = 'field-buttons';
let updating = Promise.resolve();
function syncFields() {
  updating = updating.catch(() => {}).then(async () => {
    const matches = await fieldMatches();
    const ids = [scriptId];
    const [existing] = await chrome.scripting.getRegisteredContentScripts({ ids });
    if (!matches.length) {
      if (existing) await chrome.scripting.unregisterContentScripts({ ids });
      return;
    }
    // The local test kit's manifest already covers its sample page.
    const script = {
      id: scriptId, matches, excludeMatches: [DEMO_PATTERN], runAt: 'document_end',
      allFrames: false, js: FIELD_SCRIPTS,
    };
    if (existing) await chrome.scripting.updateContentScripts([script]);
    else await chrome.scripting.registerContentScripts([script]);
  });
  return updating;
}
chrome.runtime.onInstalled.addListener(({ reason }) => {
  // Nothing works before pairing, and Chrome hides the button at first.
  if (reason === 'install') void chrome.runtime.openOptionsPage();
  return syncFields();
});
chrome.runtime.onStartup.addListener(syncFields);
// The options tab can close during a prompt, or Chrome may restore a
// withheld grant directly. Reconcile independently of the options UI.
chrome.permissions.onAdded.addListener(syncFields);
chrome.runtime.onMessage.addListener((message, sender, reply) => {
  if (sender.url !== chrome.runtime.getURL('pair.html')) return;
  if (message === 'notice') {
    reply(notice);
    notice = null;
    return;
  }
  if (message !== 'sync-fields') return;
  syncFields().then(() => reply(true), () => reply(false));
  return true;
});

async function fieldAllowed(origin) {
  return (origin === DEMO_ORIGIN && sampleKit()) || offersField(await fieldMatches(), origin);
}

chrome.permissions.onRemoved.addListener(async ({ origins }) => {
  if (!origins?.length) return;
  const sync = syncFields();
  const request = pending;
  if (request?.field && !await fieldAllowed(request.origin)) finish(request);
  // Unregistering cannot remove scripts already loaded. Notify the top
  // frames by tab ID even when Chrome no longer exposes the tab's URL.
  // A page can keep its button through another grant.
  const matches = await fieldMatches();
  for (const { id } of await chrome.tabs.query({})) {
    chrome.tabs.sendMessage(id, { matches }, { frameId: 0 }).catch(() => {});
  }
  await sync;
});

function eligible(tab) {
  return Boolean(siteFor(tab));
}

function reserve(tab) {
  const request = { tab };
  pending = request;
  request.timer = setTimeout(() => finish(request), 5 * 60000);
  chrome.action.setBadgeText({ text: '…', tabId: tab.id }).catch(() => {});
  return request;
}

async function currentDocument(tab) {
  const frame = await chrome.webNavigation.getFrame({ tabId: tab.id, frameId: 0 });
  if (frame?.documentLifecycle === 'active' && frame.url === tab.url) return frame.documentId;
}

// Returns false if the page has no sign-in form to fill.
async function start(tab) {
  if (pending || !eligible(tab)) return;
  const request = reserve(tab);
  try {
    request.document = await currentDocument(tab);
    if (pending !== request || !request.document) return finish(request);
    // activeTab belongs to this user action. Pin both executions to the
    // original document and never inject into a replacement or a subframe.
    const target = { tabId: tab.id, documentIds: [request.document] };
    await chrome.scripting.executeScript({ target, files: ['fields.js'] });
    if (pending !== request) return;
    const [{ result: accepted }] = await chrome.scripting.executeScript({
      target,
      args: [tab.url],
      func: expected => {
        if (window !== top || location.href !== expected) return false;
        const login = inspectLogin();
        if (!login) return false;
        bindLogin(login, false, () => {});
        return true;
      },
    });
    if (!accepted) {
      finish(request, '!', 'No sign-in form or code field that AuthPass can fill on this page');
      return false;
    }
  } catch {
    finish(request);
  }
}
// Why nothing was filled, until the extension page has explained it: 'no-form'
// or 'old-app'.
let notice = null;

// Without a pairing or a form there is nothing to fill. Show the connection
// and what to do next instead.
async function clicked(tab) {
  notice = null;
  if (eligible(tab) && await profileStore().catch(() => {})) {
    if (await start(tab) !== false) return;
    notice = 'no-form';
  }
  await chrome.runtime.openOptionsPage();
}
chrome.action.onClicked.addListener(clicked);

chrome.runtime.onConnect.addListener(async page => {
  const sender = page.sender;
  const field = page.name.startsWith('field:');
  const step = field ? page.name.slice(6) : page.name;
  if (!sender.tab || !eligible(sender.tab) ||
      sender.frameId !== 0 || !sender.documentId || sender.documentLifecycle !== 'active' ||
      sender.origin !== siteFor(sender.tab) || sender.url !== sender.tab.url ||
      !['both', 'username', 'password', 'code'].includes(step)) {
    page.disconnect();
    return;
  }
  if (field) {
    // A click can ask for the chooser. Only the app can approve a fill.
    if (pending || Date.now() < nextFieldPrompt) return page.disconnect();
    nextFieldPrompt = Date.now() + 1500;
  } else if (!pending || pending.page || pending.tab.id !== sender.tab.id || pending.tab.url !== sender.url ||
      pending.document !== sender.documentId) {
    return page.disconnect();
  }
  const request = field ? reserve(sender.tab) : pending;
  request.field = field;
  request.step = step;
  request.origin = sender.origin;
  request.page = page;
  page.onDisconnect.addListener(() => finish(request));
  page.onMessage.addListener(ok => finish(request, ok === true ? '✓' : '—'));
  try {
    if (field) {
      if (!await fieldAllowed(sender.origin)) return finish(request);
      request.document = await currentDocument(sender.tab);
    }
    if (pending !== request || request.document !== sender.documentId) return finish(request);
    await connect(request, step);
  } catch {
    await unanswered(request);
  }
});

async function connect(request, step) {
  const { page } = request;
  const profile = await profileStore();
  if (!profile) return unanswered(request);
  const signed = await signedRequest(profile, step, request.origin);
  if (pending !== request) return;
  const host = request.host = chrome.runtime.connectNative('app.authpass.demo');
  host.onDisconnect.addListener(() => {
    void chrome.runtime.lastError;
    if (!request.answered) void unanswered(request);
  });
  host.onMessage.addListener(async reply => {
    if (pending !== request || request.answered) return;
    request.answered = true;
    try {
      const answer = await openReply(profile, signed, reply);
      if (request.field && !await fieldAllowed(request.origin)) return finish(request);
      const current = await chrome.tabs.get(request.tab.id);
      const document = await currentDocument(current);
      const expected = step === 'both' ? ['username', 'password'] : [step];
      if (pending !== request || document !== request.document ||
          siteFor(current) !== request.origin || current.url !== request.tab.url ||
          Object.keys(answer).length !== expected.length ||
          !expected.every(key => typeof answer[key] === 'string') ||
          (step === 'code' && !/^\d{6,10}$/.test(answer.code))) return finish(request);
      page.postMessage(answer);
    } catch {
      finish(request);
    }
  });
  host.postMessage(signed);
}

chrome.webNavigation.onBeforeNavigate.addListener(({ tabId, frameId }) => {
  if (frameId === 0 && pending?.tab.id === tabId) finish(pending);
});
chrome.tabs.onUpdated.addListener((id, change) => {
  if (pending?.tab.id === id && (change.status === 'loading' || change.url)) finish(pending);
});
chrome.tabs.onActivated.addListener(({ tabId, windowId }) => {
  if (pending?.tab.windowId === windowId && pending.tab.id !== tabId) finish(pending);
});
chrome.tabs.onReplaced.addListener((_, id) => {
  if (pending?.tab.id === id) finish(pending);
});
chrome.tabs.onRemoved.addListener(id => {
  if (pending?.tab.id === id) finish(pending);
});
