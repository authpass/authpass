// Generated in a private directory for this one synthetic origin and run.
importScripts('config.js');

let pending;

function finish(request, text = '—') {
  if (pending !== request) return;
  pending = undefined;
  clearTimeout(request.timer);
  request.page?.disconnect();
  request.host?.disconnect();
  chrome.action.setBadgeText({ text, tabId: request.tab.id }).catch(() => {});
}

function eligible(tab) {
  return tab.active && !tab.pendingUrl && tab.status === 'complete' &&
    tab.url?.startsWith(DEMO_ORIGIN + '/');
}

// No popup, externally connectable page, or page-triggered operation.
async function start(tab) {
  if (pending || !eligible(tab)) return;
  const request = { tab };
  pending = request;
  request.timer = setTimeout(() => finish(request), 90000);
  try {
    await chrome.action.setBadgeText({ text: '…', tabId: tab.id });
    if (pending !== request) return;
    const [frame] = await chrome.scripting.executeScript({
      target: { tabId: tab.id, frameIds: [0] }, files: ['fields.js'],
    });
    if (!frame.result || !frame.documentId) return finish(request, '!');
    request.document = frame.documentId;
    connect(request);
  } catch {
    finish(request);
  }
}
chrome.action.onClicked.addListener(start);

chrome.runtime.onConnect.addListener(page => {
  const request = pending;
  const sender = page.sender;
  if (!request || request.page || sender.tab?.id !== request.tab.id ||
      sender.frameId !== 0 || !sender.documentId || sender.documentLifecycle !== 'active' ||
      sender.origin !== DEMO_ORIGIN || sender.url !== request.tab.url ||
      !['both', 'username', 'password'].includes(page.name)) {
    page.disconnect();
    return;
  }
  request.page = page;
  page.onDisconnect.addListener(() => finish(request));
  page.onMessage.addListener(ok => finish(request, ok === true ? '✓' : '—'));
  connect(request);
});

// Injection and the content script's port can arrive in either order.
function connect(request) {
  const { page, document } = request;
  if (pending !== request || !page || !document || request.host) return;
  if (page.sender.documentId !== document) return finish(request);
  const host = request.host = chrome.runtime.connectNative('app.authpass.demo');
  host.onDisconnect.addListener(() => {
    void chrome.runtime.lastError;
    if (!request.answered) finish(request);
  });
  host.onMessage.addListener(async answer => {
    if (pending !== request || request.answered) return;
    request.answered = true;
    try {
      const current = await chrome.tabs.get(request.tab.id);
      const expected = page.name === 'both' ? ['username', 'password'] : [page.name];
      if (pending !== request || !eligible(current) || current.url !== request.tab.url ||
          Object.keys(answer).length !== expected.length ||
          !expected.every(key => typeof answer[key] === 'string')) return finish(request);
      page.postMessage(answer);
    } catch {
      finish(request);
    }
  });
  host.postMessage({ origin: page.sender.origin, step: page.name, run: DEMO_RUN });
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
