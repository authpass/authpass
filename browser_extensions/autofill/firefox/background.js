// Firefox event page. No pending click or approval is restored on wake-up.
let pending;

function ready(tab) {
  return tab?.active === true && tab.incognito === false && !tab.discarded && !tab.hidden &&
    tab.status === 'complete' && !tab.pendingUrl && eligibleOrigin(tab.url);
}

function finish(request, text = '—', title = browser.runtime.getManifest().action.default_title) {
  if (pending !== request) return;
  pending = undefined;
  clearTimeout(request.timer);
  request.host?.disconnect();
  request.page?.disconnect();
  const tabId = request.tab.id;
  browser.action.setBadgeText({ tabId, text }).catch(() => {});
  browser.action.setTitle({ tabId, title }).catch(() => {});
}

function topFrame(tab) {
  return browser.webNavigation.getFrame({ tabId: tab.id, frameId: 0 });
}

function matches(request, tab) {
  return tab?.id === request.tab.id && tab.windowId === request.tab.windowId &&
    ready(tab) && tab.url === request.tab.url;
}

function currentFrame(frame, tab) {
  return frame?.frameId === 0 && frame.parentFrameId === -1 && frame.url === tab.url &&
    typeof frame.documentId === 'string' && frame.documentId.length > 0 && !frame.errorOccurred &&
    (frame.documentLifecycle === undefined || frame.documentLifecycle === 'active');
}

// Firefox has neither documentLifecycle nor pendingUrl. Ask for the current
// top frame by frame ID, never by document ID alone (which could be cached).
// Also require a live, visible document before sending either request or reply.
async function current(request) {
  if (pending !== request) return false;
  const { tab, documentId, target } = request;
  const frame = await topFrame(tab);
  if (!currentFrame(frame, tab) || frame.documentId !== documentId) return false;
  const results = await browser.scripting.executeScript({
    target, args: [tab.url],
    func: url => window === top && location.href === url && window.origin === location.origin &&
      document.readyState === 'complete' && document.visibilityState === 'visible' && !document.prerendering,
  });
  // AuthPass may have OS focus. The last active Firefox window still has
  // to be the one that received the toolbar click.
  const [now] = await browser.tabs.query({ active: true, lastFocusedWindow: true });
  return pending === request && matches(request, now) && results.length === 1 &&
    results[0].frameId === 0 && results[0].documentId === documentId && results[0].result === true;
}

async function clicked(tab) {
  if (pending) return;
  if (!ready(tab)) return browser.runtime.openOptionsPage();
  const request = pending = { tab, token: crypto.randomUUID() };
  request.timer = setTimeout(() => finish(request), 300000);
  try {
    const frame = await topFrame(tab);
    if (!currentFrame(frame, tab)) return finish(request);
    request.documentId = frame.documentId;
    request.target = { tabId: tab.id, documentIds: [frame.documentId] };
    request.profile = await profileStore();
    if (pending !== request) return;
    if (!request.profile) {
      finish(request);
      return browser.runtime.openOptionsPage();
    }
    if (!await current(request)) return finish(request);
    await browser.scripting.executeScript({ target: request.target, files: ['fields.js', 'content.js'] });
    if (pending !== request) return;
    const [bound] = await browser.scripting.executeScript({
      target: request.target, args: [tab.url, request.token],
      func: (url, token) => firefoxLogin(url, token),
    });
    if (bound?.result !== true || bound.documentId !== request.documentId || bound.frameId !== 0) {
      finish(request, '!', 'No supported empty form on this page');
    }
  } catch {
    finish(request);
  }
}

function expectedFields(step, options) {
  if (step === 'both') return ['username', 'password'];
  if (step === 'new-login') {
    return JSON.parse(options).username === '' ? ['username', 'password'] : ['password'];
  }
  return [step];
}

async function ask(request, { step, options }) {
  const { profile, tab } = request;
  if (!['both', 'username', 'password', 'code', 'new-login'].includes(step) ||
      (step === 'new-login' ? typeof options !== 'string' : options !== undefined) ||
      !await current(request)) return finish(request);
  const keys = expectedFields(step, options);
  let run;
  try {
    run = await discoverRun();
  } catch (error) {
    if (error instanceof IncompatibleBridge || !await current(request)) throw error;
    await startApp();
    run = await startedRun(() => pending === request);
  }
  if (pending !== request) return;
  const status = await pairingStatus(profile, run);
  if ((step === 'new-login' && status.newLogin !== true) || (step === 'code' && status.codes !== true)) {
    return finish(request, '!', 'Update AuthPass to fill this form');
  }
  if (pending !== request) return;
  const signed = await signedRequest(profile, step, eligibleOrigin(tab.url), undefined, run, undefined, options);
  if (!await current(request)) return finish(request);
  const host = request.host = browser.runtime.connectNative('app.authpass.demo');
  host.onDisconnect.addListener(() => {
    if (!request.answered) finish(request);
  });
  host.onMessage.addListener(async reply => {
    if (pending !== request || request.answered) return;
    request.answered = true;
    try {
      const answer = await openReply(profile, signed, reply);
      if (Object.keys(answer).length !== keys.length ||
          !keys.every(key => typeof answer[key] === 'string') ||
          (step === 'code' && !/^\d{6,10}$/.test(answer.code)) ||
          !await current(request)) return finish(request);
      request.page.postMessage(answer);
    } catch {
      finish(request);
    }
  });
  host.postMessage(signed);
}

browser.runtime.onConnect.addListener(page => {
  const request = pending;
  const sender = page.sender;
  if (!request?.profile || request.page || page.name !== request.token ||
      sender?.id !== browser.runtime.id || sender.frameId !== 0 ||
      !sender.documentId || sender.documentId !== request.documentId ||
      (sender.documentLifecycle !== undefined && sender.documentLifecycle !== 'active') ||
      !matches(request, sender.tab) || sender.url !== request.tab.url ||
      sender.origin !== eligibleOrigin(request.tab.url)) return page.disconnect();
  request.page = page;
  page.onDisconnect.addListener(() => {
    request.page = undefined;
    finish(request);
  });
  let asked = false;
  page.onMessage.addListener(message => {
    if (asked) return finish(request, request.answered && message === true ? '✓' : '—');
    asked = true;
    ask(request, message).catch(() => {
      if (pending !== request) return;
      finish(request, '!', 'Check the connection to AuthPass');
      void browser.runtime.openOptionsPage();
    });
  });
});

function cancel(id) {
  if (pending && pending.tab.id === id) finish(pending);
}

for (const event of [browser.webNavigation.onBeforeNavigate, browser.webNavigation.onCommitted,
  browser.webNavigation.onHistoryStateUpdated, browser.webNavigation.onReferenceFragmentUpdated]) {
  event.addListener(({ tabId, frameId }) => {
    if (frameId === 0) cancel(tabId);
  });
}
browser.tabs.onUpdated.addListener((id, change) => {
  if (change.status === 'loading' || change.url || change.hidden || change.discarded) cancel(id);
});
browser.tabs.onActivated.addListener(({ tabId, windowId }) => {
  if (pending?.tab.windowId === windowId && pending.tab.id !== tabId) finish(pending);
});
browser.tabs.onDetached.addListener(cancel);
browser.tabs.onRemoved.addListener(cancel);
browser.windows.onFocusChanged.addListener(id => {
  if (pending && id !== browser.windows.WINDOW_ID_NONE && id !== pending.tab.windowId) finish(pending);
});
browser.action.onClicked.addListener(clicked);
browser.runtime.onInstalled.addListener(({ reason }) => {
  if (reason === 'install') void browser.runtime.openOptionsPage();
});
