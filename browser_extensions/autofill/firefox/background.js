// Firefox event page. No pending click or approval is restored on wake-up.
let pending;
const split = splitLogin();
// Keep the toolbar independent of optional site access. Firefox owns the
// grants. Recheck them on each inline request and before releasing the reply.
let updating = Promise.resolve();
function syncFields() {
  updating = updating.catch(() => {}).then(async () => {
    const matches = await fieldMatches();
    const id = 'field-buttons';
    const ids = [id];
    const existing = await browser.scripting.getRegisteredContentScripts({ ids });
    if (!matches.length) {
      if (existing.length) await browser.scripting.unregisterContentScripts({ ids });
    } else {
      const script = { id, matches, js: ['fields.js', 'content.js', 'button.js'],
        allFrames: false, runAt: 'document_idle' };
      if (existing.length) await browser.scripting.updateContentScripts([script]);
      else await browser.scripting.registerContentScripts([script]);
    }
    return true;
  });
  return updating;
}

function refreshFields() {
  void syncFields().catch(() => {});
}
browser.permissions.onAdded.addListener(refreshFields);
browser.runtime.onStartup.addListener(refreshFields);
browser.permissions.onRemoved.addListener(async change => {
  if (!change.origins?.length) return;
  split.clear();
  if (pending?.field) finish(pending);
  refreshFields();
  // Unregistering leaves scripts in documents which are already open.
  const matches = await fieldMatches().catch(() => []);
  for (const { id } of await browser.tabs.query({})) {
    browser.tabs.sendMessage(id, { matches }, { frameId: 0 }).catch(() => {});
  }
});
browser.runtime.onMessage.addListener((message, sender) => {
  if (message === 'sync-fields' && sender.url === browser.runtime.getURL('pair.html')) {
    return syncFields();
  }
  if (message === 'username-edited' && sender.tab && sender.frameId === 0) {
    split.edited(sender.tab.id, sender.documentId);
  }
});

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
  if (request.field && !offersField(await fieldMatches(), eligibleOrigin(tab.url))) return false;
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
      finish(request, '!', 'No supported form on this page');
    }
  } catch {
    finish(request);
  }
}

function expectedFields(step, options) {
  if (step === 'both' || step === 'save-login') return ['username', 'password'];
  if (step === 'new-login') {
    return JSON.parse(options).username === '' ? ['username', 'password'] : ['password'];
  }
  return [step];
}

async function ask(request, { step, options }) {
  const { tab } = request;
  if (!['both', 'username', 'password', 'code', 'new-login', 'remember-username',
    'next-password', 'save-password', 'save-login'].includes(step) ||
      (['new-login', 'remember-username', 'save-password', 'save-login'].includes(step)
        ? typeof options !== 'string' : options !== undefined) ||
      !await current(request)) return finish(request);
  const profile = request.profile ??= await profileStore();
  if (pending !== request) return;
  if (!profile) {
    finish(request);
    return browser.runtime.openOptionsPage();
  }
  const origin = eligibleOrigin(tab.url);
  const first = split.take(tab, origin, profile.app);
  if (step === 'remember-username') {
    request.first = { username: options };
    request.answered = true;
    return request.page.postMessage({ remembered: true });
  }
  if (step === 'save-password') {
    options = combinedLogin(first, options);
    if (!options) return finish(request, '!', 'Click AuthPass on the username screen first');
    step = 'save-login';
  }
  const saving = step === 'save-login';
  const replace = saving && JSON.parse(options).replace === true;
  const follow = step === 'next-password';
  if (follow) step = 'password';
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
  const status = await pairingStatus(profile, run, saving);
  if ((saving && typeof status.saveKey !== 'string') ||
      (step === 'new-login' && status.newLogin !== true) || (step === 'code' && status.codes !== true)) {
    return finish(request, '!', 'Update AuthPass to fill this form');
  }
  if (pending !== request) return;
  if (saving) options = await sealLogin(status.saveKey, origin, options);
  if (follow && status.splitLogin === true && first?.nonce) options = first.nonce;
  const nonce = step === 'username' ? crypto.randomUUID() : undefined;
  const signed = await signedRequest(profile, step, origin, nonce, run, undefined, options);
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
      if (saving && answer.saved === true) {
        if (Object.keys(answer).length !== 1 || !await current(request)) return finish(request);
        return request.page.postMessage({ saved: true });
      }
      // Only a completed ordinary login allows choosing a different account.
      if (saving && !replace) return finish(request);
      if (Object.keys(answer).length !== keys.length ||
          !keys.every(key => typeof answer[key] === 'string') ||
          (step === 'code' && !/^\d{6,10}$/.test(answer.code)) ||
          !await current(request)) return finish(request);
      if (nonce) request.first = { username: answer.username, nonce };
      request.page.postMessage(answer);
    } catch {
      finish(request);
    }
  });
  host.postMessage(signed);
}

let nextFieldPrompt = 0;
browser.runtime.onConnect.addListener(page => {
  const sender = page.sender;
  if (sender?.id !== browser.runtime.id || sender.frameId !== 0 ||
      !sender.documentId || !ready(sender.tab) ||
      (sender.documentLifecycle !== undefined && sender.documentLifecycle !== 'active') ||
      sender.url !== sender.tab.url || sender.origin !== eligibleOrigin(sender.url)) return page.disconnect();
  if (page.name === 'field') {
    if (pending || Date.now() < nextFieldPrompt) return page.disconnect();
    nextFieldPrompt = Date.now() + 1500;
    const { tab, documentId } = sender;
    const inline = pending = { tab, documentId, field: true,
      target: { tabId: tab.id, documentIds: [documentId] } };
    inline.timer = setTimeout(() => finish(inline), 300000);
  } else if (!pending?.profile || pending.page || page.name !== pending.token ||
      sender.documentId !== pending.documentId || !matches(pending, sender.tab)) return page.disconnect();
  const request = pending;
  request.page = page;
  page.onDisconnect.addListener(() => {
    request.page = undefined;
    finish(request);
  });
  let asked = false;
  page.onMessage.addListener(message => {
    if (pending !== request) return;
    if (asked) {
      if (request.first && message === true) {
        const { username, nonce } = request.first;
        split.remember(request.tab, sender.origin, request.documentId, request.profile.app, username, nonce);
        if (!nonce) return finish(request, '1', 'Click AuthPass again on the password screen before signing in');
      }
      return finish(request, request.answered && message === true ? '✓' : '—');
    }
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
  event.addListener(details => {
    if (details.frameId === 0) {
      split.navigate(details.tabId, details.url, details);
      cancel(details.tabId);
    }
  });
}
browser.tabs.onUpdated.addListener((id, change) => {
  if (change.url || change.hidden || change.discarded) split.navigate(id, change.url);
  if (change.status === 'loading' || change.url || change.hidden || change.discarded) cancel(id);
});
browser.tabs.onActivated.addListener(({ tabId, windowId }) => {
  split.clear();
  if (pending?.tab.windowId === windowId && pending.tab.id !== tabId) finish(pending);
});
function forget(id) {
  split.navigate(id);
  cancel(id);
}
browser.tabs.onDetached.addListener(forget);
browser.tabs.onRemoved.addListener(forget);
browser.windows.onFocusChanged.addListener(id => {
  if (pending && id !== browser.windows.WINDOW_ID_NONE && id !== pending.tab.windowId) finish(pending);
});
browser.action.onClicked.addListener(clicked);
browser.runtime.onInstalled.addListener(({ reason }) => {
  refreshFields();
  if (reason === 'install') void browser.runtime.openOptionsPage();
});
