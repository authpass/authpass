importScripts('site.js', 'profile.js');

let pending;
let nextFieldPrompt = 0;

function finish(request, text = '—') {
  if (pending !== request) return;
  pending = undefined;
  clearTimeout(request.timer);
  request.page?.disconnect();
  request.host?.disconnect();
  chrome.action.setBadgeText({ text, tabId: request.tab.id }).catch(() => {});
  chrome.action.setTitle({
    tabId: request.tab.id,
    title: text === '!' ? 'Open AuthPass and check the connection in extension options'
      : chrome.runtime.getManifest().action.default_title,
  }).catch(() => {});
}

function siteFor(tab) {
  if (!tab?.active || tab.incognito || tab.pendingUrl || tab.status !== 'complete') return;
  try {
    const url = new URL(tab.url);
    if (url.protocol !== 'https:' || url.username || url.password ||
        !url.hostname.includes('.') || url.hostname.endsWith('.') ||
        /(^|\.)xn--|\.(localhost|\d+)$/.test(url.hostname)) return;
    return url.origin;
  } catch {
    return;
  }
}

function eligible(tab) {
  return Boolean(siteFor(tab));
}

function reserve(tab) {
  const request = { tab };
  pending = request;
  request.timer = setTimeout(() => finish(request), 90000);
  chrome.action.setBadgeText({ text: '…', tabId: tab.id }).catch(() => {});
  return request;
}

async function currentDocument(tab) {
  const frame = await chrome.webNavigation.getFrame({ tabId: tab.id, frameId: 0 });
  if (frame?.documentLifecycle === 'active' && frame.url === tab.url) return frame.documentId;
}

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
    if (!accepted) finish(request, '!');
  } catch {
    finish(request);
  }
}
chrome.action.onClicked.addListener(tab => {
  if (eligible(tab)) return start(tab);
  return chrome.runtime.openOptionsPage();
});

chrome.runtime.onConnect.addListener(async page => {
  const sender = page.sender;
  const field = page.name.startsWith('field:');
  const step = field ? page.name.slice(6) : page.name;
  if (!sender.tab || !eligible(sender.tab) ||
      sender.frameId !== 0 || !sender.documentId || sender.documentLifecycle !== 'active' ||
      sender.origin !== siteFor(sender.tab) || sender.url !== sender.tab.url ||
      (field && sender.origin !== DEMO_ORIGIN) ||
      !['both', 'username', 'password'].includes(step)) {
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
  request.origin = sender.origin;
  request.page = page;
  page.onDisconnect.addListener(() => finish(request));
  page.onMessage.addListener(ok => finish(request, ok === true ? '✓' : '—'));
  try {
    if (field) request.document = await currentDocument(sender.tab);
    if (pending !== request || request.document !== sender.documentId) return finish(request);
    await connect(request, step);
  } catch {
    finish(request, '!');
  }
});

async function connect(request, step) {
  const { page } = request;
  const profile = await profileStore();
  if (!profile) return finish(request, '!');
  const signed = await signedRequest(profile, step, request.origin);
  if (pending !== request) return;
  const host = request.host = chrome.runtime.connectNative('app.authpass.demo');
  host.onDisconnect.addListener(() => {
    void chrome.runtime.lastError;
    if (!request.answered) finish(request, '!');
  });
  host.onMessage.addListener(async reply => {
    if (pending !== request || request.answered) return;
    request.answered = true;
    try {
      const answer = await openReply(profile, signed, reply);
      const current = await chrome.tabs.get(request.tab.id);
      const document = await currentDocument(current);
      const expected = step === 'both' ? ['username', 'password'] : [step];
      if (pending !== request || document !== request.document ||
          siteFor(current) !== request.origin || current.url !== request.tab.url ||
          Object.keys(answer).length !== expected.length ||
          !expected.every(key => typeof answer[key] === 'string')) return finish(request);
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
