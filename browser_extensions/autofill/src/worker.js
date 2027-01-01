importScripts('site.js', 'fields.js', 'profile.js');

let pending;
const split = splitLogin();
// AuthPass answers one request at a time. Even if the user leaves the page,
// the next request must wait for an outstanding status check to finish.
let checking;
let nextFieldPrompt = 0;

function finish(request, text, title = chrome.runtime.getManifest().action.default_title) {
  if (pending !== request) return;
  pending = undefined;
  // Without an answer. Otherwise, a page could take the window away just before
  // a click, for example with a download, and open the next one with it.
  if (request.passkey && (request.host || request.starting) && text === undefined) pausePasskeys(request.origin);
  clearTimeout(request.timer);
  request.page?.disconnect();
  request.host?.disconnect();
  chrome.action.setBadgeText({ text: text ?? '—', tabId: request.tab.id }).catch(() => {});
  chrome.action.setTitle({ tabId: request.tab.id, title }).catch(() => {});
}

// Refusing a request in AuthPass and losing the connection look the same
// here. Open the setup page only if AuthPass does not confirm the pairing.
async function unanswered(request) {
  if (pending !== request) return;
  finish(request, '!', 'AuthPass did not fill this page. Open AuthPass, then try again');
  try {
    checking = profileStore().then(profile => pairingStatus(profile));
    const { codes, frames } = await checking;
    if (pending) return;
    // AuthPass 1.10.0 fills logins, but refuses to answer these requests.
    if (request.step === 'code' && codes !== true) notice = 'old-app';
    else if (request.chain?.length > 1 && frames !== true) notice = 'old-app-frame';
    else return;
    chrome.action.setTitle({ tabId: request.tab.id, title: 'Update AuthPass to fill this page' }).catch(() => {});
  } catch {
    if (pending) return;
  }
  await chrome.runtime.openOptionsPage();
}

// Every request begins with a click, so it may start AuthPass. That takes a
// while, and ends once the request does. If it doesn't work, the next clicks
// don't wait for it again for a while.
let nextStart = 0;
async function runFor(request) {
  try {
    return await discoverRun();
  } catch (error) {
    if (error instanceof IncompatibleBridge || Date.now() < nextStart) throw error;
  }
  request.starting = true;
  try {
    await startApp();
    const run = await startedRun(() => pending === request);
    // AuthPass gets the whole time to answer.
    if (pending === request) limit(request);
    return run;
  } catch (error) {
    if (pending === request) nextStart = Date.now() + 5 * 60000;
    throw error;
  } finally {
    request.starting = false;
  }
}

function ready(tab) {
  return Boolean(tab?.active && !tab.incognito && !tab.pendingUrl && tab.status === 'complete');
}

// Chrome tells the address of a tab only with access to its top page.
function siteFor(tab) {
  if (ready(tab)) return eligibleOrigin(tab.url);
}

function framesIn(tab) {
  return chrome.webNavigation.getAllFrames({ tabId: tab.id });
}

// The document in a frame, then those of the pages above it, up to the top
// one. All of it comes from Chrome. Nothing if they can't be the same site,
// which AuthPass checks again with its list of shared hosts.
function chainOf(frames, frameId) {
  const host = origin => new URL(origin).hostname;
  const chain = [];
  for (let id = frameId; id >= 0;) {
    const frame = frames?.find(it => it.frameId === id);
    const origin = eligibleOrigin(frame?.url);
    if (!origin || !frame.documentId || frame.documentLifecycle !== 'active' ||
        frame.frameType === 'fenced_frame' || chain.length > 4 ||
        (chain.length && !maybeSameSite(host(origin), host(chain[0].origin)))) return;
    chain.push({ frameId: id, documentId: frame.documentId, url: frame.url, origin });
    id = frame.parentFrameId;
  }
  // Another page can be kept ready in the same tab, with its own top frame.
  if (chain.at(-1)?.frameId === 0) return chain;
}

// Chrome owns the list of grants. Never persist URLs from browsing or
// turn an activeTab gesture into continuing permission.
let updating = Promise.resolve();
function syncFields() {
  updating = updating.catch(() => {}).then(async () => {
    const scripts = await siteScripts();
    const existing = (await chrome.scripting.getRegisteredContentScripts()).map(({ id }) => id);
    const old = existing.filter(id => !scripts.some(it => it.id === id));
    if (old.length) await chrome.scripting.unregisterContentScripts({ ids: old });
    for (const script of scripts) {
      if (existing.includes(script.id)) await chrome.scripting.updateContentScripts([script]);
      else await chrome.scripting.registerContentScripts([script]);
    }
  });
  return updating;
}

async function siteScripts() {
  const matches = await fieldMatches();
  if (!matches.length) return [];
  const passkeys = await passkeySettings();
  // The local test kit's manifest already covers its sample page.
  const excludeMatches = [DEMO_PATTERN];
  return [
    { id: 'field-buttons', matches, excludeMatches, runAt: 'document_end', allFrames: true, js: FIELD_SCRIPTS },
    // Pages stay untouched if AuthPass leaves passkeys to Chrome anyway, as on
    // a Mac. Embedded pages are left to Chrome, too.
    ...passkeys.available ? PASSKEY_SCRIPTS.map(script => ({
      id: 'passkeys-' + script.world.toLowerCase(), matches, runAt: 'document_start', allFrames: false,
      excludeMatches: [...excludeMatches, ...passkeys.chrome.map(host => 'https://' + host + '/*')], ...script,
    })) : [],
  ];
}

// Every answer to the question for the status tells whether AuthPass does
// passkeys here. That can change with an update of either side.
async function learnPasskeys({ passkeys }) {
  const available = Boolean(passkeys?.includes?.('get'));
  if ((await passkeySettings()).available === available) return;
  await passkeySettings(() => ({ available }));
  await syncFields();
}

// Without a question from the user, so stay out of the way of one.
async function askForPasskeys() {
  if (pending) return;
  try {
    const profile = await profileStore();
    await checking?.catch(() => {});
    if (!profile || pending) return;
    checking = pairingStatus(profile);
    await learnPasskeys(await checking);
  } catch {
    // AuthPass isn't open. Keep what we know.
  }
}

async function useChrome(host, prefer) {
  await passkeySettings(({ chrome }) => ({
    chrome: [...chrome.filter(it => it !== host), ...prefer ? [host] : []].sort(),
  }));
  await syncFields();
}

chrome.runtime.onInstalled.addListener(({ reason }) => {
  // Nothing works before pairing, and Chrome hides the button at first.
  if (reason === 'install') void chrome.runtime.openOptionsPage();
  return syncFields().then(askForPasskeys);
});
chrome.runtime.onStartup.addListener(() => syncFields().then(askForPasskeys));
// The options tab can close during a prompt, or Chrome may restore a
// withheld grant directly. Reconcile independently of the options UI.
chrome.permissions.onAdded.addListener(syncFields);
chrome.runtime.onMessage.addListener((message, sender, reply) => {
  if (message === 'username-edited' && sender.tab && sender.frameId === 0) {
    split.edited(sender.tab.id, sender.documentId);
    return;
  }
  if (sender.url !== chrome.runtime.getURL('pair.html')) return;
  if (message === 'notice') {
    reply(notice);
    notice = null;
    return;
  }
  // Also called after the setup page asked AuthPass for its status.
  const work = message === 'sync-fields' ? syncFields()
    : message?.status ? learnPasskeys(message.status)
      : typeof message?.askAgain === 'string' ? useChrome(message.askAgain, false) : null;
  if (!work) return;
  work.then(() => reply(true), () => reply(false));
  return true;
});

async function fieldAllowed(origin) {
  return (origin === DEMO_ORIGIN && sampleKit()) || offersField(await fieldMatches(), origin);
}

chrome.permissions.onRemoved.addListener(async ({ origins }) => {
  if (!origins?.length) return;
  split.clear();
  const sync = syncFields();
  const request = pending;
  // The toolbar needs such a grant for an embedded page too.
  if ((request?.field || request?.passkey || request?.chain?.length > 1) &&
      !await fieldAllowed(request.origin ?? request.chain[0].origin)) finish(request);
  // Unregistering cannot remove scripts already loaded. Notify all frames
  // by tab ID even when Chrome no longer exposes the tab's URL.
  // A page can keep its button through another grant.
  const matches = await fieldMatches();
  for (const { id } of await chrome.tabs.query({})) {
    chrome.tabs.sendMessage(id, { matches }).catch(() => {});
  }
  await sync;
});

function eligible(tab) {
  return Boolean(siteFor(tab));
}

function limit(request) {
  clearTimeout(request.timer);
  request.timer = setTimeout(() => finish(request), 5 * 60000);
}

function reserve(tab) {
  const request = { tab };
  pending = request;
  limit(request);
  chrome.action.setBadgeText({ text: '…', tabId: tab.id }).catch(() => {});
  return request;
}

// Steps that fill what is saved already.
const LOGIN_STEPS = ['both', 'username', 'password', 'code', 'save-login',
  'remember-username', 'save-password'];

// Looks for a form in this document and returns its step, if any. Starts to
// fill it if that is one of these steps.
// Pin the execution to that document and never inject into a replacement.
async function formIn(tab, { documentId, url }, steps = []) {
  const target = { tabId: tab.id, documentIds: [documentId] };
  await chrome.scripting.executeScript({ target, files: ['fields.js'] });
  const [{ result }] = await chrome.scripting.executeScript({
    target,
    args: [url, steps],
    func: (expected, steps) => {
      if (location.href !== expected) return null;
      const login = inspectLogin();
      if (!login) return null;
      if (steps.includes(login.step)) bindLogin(login, false, () => {});
      return login.step;
    },
  });
  return result;
}

// Returns why there is nothing to fill, as a notice for the extension page.
async function start(tab) {
  if (pending || !eligible(tab)) return;
  const request = reserve(tab);
  try {
    const frames = await framesIn(tab);
    const page = chainOf(frames, 0);
    if (pending !== request || page?.[0].url !== tab.url) return finish(request);
    // activeTab belongs to this user action. It covers the origin of the top
    // page, and nothing that is embedded from elsewhere.
    request.chain = page;
    const own = await formIn(tab, page[0], LOGIN_STEPS);
    if (LOGIN_STEPS.includes(own) || pending !== request) return;

    const hosts = new Set();
    const forms = [];
    const signUps = [];
    await Promise.all(frames.filter(it => it.frameId !== 0).map(async ({ frameId }) => {
      const chain = chainOf(frames, frameId);
      if (!chain) return;
      const [{ origin }] = chain;
      if (origin !== page[0].origin && !await fieldAllowed(origin)) {
        if (fieldPattern(origin)) hosts.add(new URL(origin).hostname);
      } else {
        const step = await formIn(tab, chain[0]).catch(() => null);
        if (step) (step === 'new-login' ? signUps : forms).push({ chain, step });
      }
    }));
    if (pending !== request) return;
    // A login comes before a new one, wherever it is on the page.
    if (!forms.length) forms.push(...own ? [{ chain: page, step: own }] : signUps);
    // Don't guess between several.
    if (forms.length === 1) {
      const [{ chain, step }] = forms;
      request.chain = chain;
      if (await formIn(tab, chain[0], [step]) === step || pending !== request) return;
    }
    if (!forms.length && hosts.size) {
      const [{ result }] = await chrome.scripting.executeScript({
        target: { tabId: tab.id, documentIds: [page[0].documentId] }, func: () => unusableHosts(),
      });
      if (pending !== request) return;
      result.forEach(host => hosts.delete(host));
    }
    finish(request, '!', 'No sign-in form or code field that AuthPass can fill on this page');
    // Never ask for a whole list. A page can embed as many as it likes.
    return !forms.length && hosts.size && hosts.size <= 3 ? { hosts: [...hosts].sort() } : 'no-form';
  } catch {
    finish(request);
  }
}
// Why nothing was filled, until the extension page has explained it: 'no-form',
// 'old-app', 'old-app-frame', 'old-app-new-login' or the hosts of embedded pages
// it can't look at.
let notice = null;

// Without a pairing or a form there is nothing to fill. Show the connection
// and what to do next instead.
async function clicked(tab) {
  notice = null;
  if (eligible(tab) && await profileStore().catch(() => {})) {
    const reason = await start(tab);
    if (!reason) return;
    notice = reason;
  }
  await chrome.runtime.openOptionsPage();
}
chrome.action.onClicked.addListener(clicked);

chrome.runtime.onConnect.addListener(async page => {
  const sender = page.sender;
  const field = page.name.startsWith('field:');
  const action = field ? page.name.slice(6) : page.name;
  const step = action === 'next-password' ? 'password' : action === 'save-password' ? 'save-login' : action;
  if (['passkey:get', 'passkey:create'].includes(page.name)) return askPasskey(page);
  // A sandboxed frame has the address of its site, but not its origin.
  if (!ready(sender.tab) || !sender.documentId || sender.documentLifecycle !== 'active' ||
      !sender.origin || sender.origin !== eligibleOrigin(sender.url) ||
      (action !== step || step === 'remember-username') && sender.frameId !== 0 ||
      ![...LOGIN_STEPS, 'new-login'].includes(step)) {
    page.disconnect();
    return;
  }
  if (field) {
    // A click can ask for the chooser. Only the app can approve a fill.
    if (pending || Date.now() < nextFieldPrompt) return page.disconnect();
    nextFieldPrompt = Date.now() + 1500;
  } else if (!pending || pending.page || pending.tab.id !== sender.tab.id ||
      pending.chain?.[0].documentId !== sender.documentId) {
    return page.disconnect();
  }
  const request = field ? reserve(sender.tab) : pending;
  if (action !== 'next-password' && action !== 'save-password') split.clear();
  request.follow = action === 'next-password';
  request.field = field;
  request.step = step;
  request.origin = sender.origin;
  request.page = page;
  page.onDisconnect.addListener(() => finish(request));
  const described = Promise.withResolvers();
  page.onMessage.addListener(ok => {
    if (pending !== request) return;
    if (['remember-username', 'new-login', 'save-login'].includes(step) && !request.described) {
      request.described = true;
      request.options = ok;
      return described.resolve();
    }
    if (ok === true && request.first) {
      const { app, username, nonce } = request.first;
      split.remember(sender.tab, sender.origin, sender.documentId, app, username, nonce);
      if (step === 'remember-username') {
        return finish(request, '1', 'Click AuthPass again on the password screen before signing in');
      }
    }
    finish(request, ok === true ? '✓' : '—');
    // AuthPass can have been updated since the last time.
    if (ok === true) setTimeout(askForPasskeys, 1000);
  });
  try {
    if (field) {
      if (!await fieldAllowed(sender.origin)) return finish(request);
      request.chain = chainOf(await framesIn(sender.tab), sender.frameId);
    }
    const own = request.chain?.[0];
    if (pending !== request || own?.documentId !== sender.documentId ||
        own.url !== sender.url || own.origin !== sender.origin) return finish(request);
    if (['remember-username', 'new-login', 'save-login'].includes(step)) {
      // The page sends this right away. Without it, the request ends by itself.
      await described.promise;
      if (pending !== request) return;
      if (action === 'remember-username' || action === 'save-password') {
        const profile = request.profile = await profileStore();
        if (pending !== request || !profile?.app) return finish(request);
        if (action === 'remember-username') {
          request.first = { app: profile.app, username: request.options };
          return page.postMessage({ remembered: true });
        }
        request.options = combinedLogin(split.take(sender.tab, sender.origin, profile.app), request.options);
        if (!request.options) return finish(request, '!', 'Click AuthPass on the username screen first');
      }
      if (!await canSaveLogin(request)) return;
    }
    await connect(request, step);
  } catch {
    await unanswered(request);
  }
});

// An AuthPass that doesn't know this step never gets to see it, or the user name
// from the page.
async function canSaveLogin(request) {
  if (pending !== request || typeof request.options !== 'string') {
    finish(request);
    return false;
  }
  const profile = request.profile ??= await profileStore();
  if (!profile) {
    await unanswered(request);
    return false;
  }
  await checking?.catch(() => {});
  // The request goes to this AuthPass or none, as another one could be older.
  const run = request.run = await runFor(request);
  if (pending !== request) return false;
  const typed = request.step === 'save-login';
  checking = pairingStatus(profile, run, typed);
  const { newLogin, saveKey } = await checking;
  if (pending !== request) return false;
  if (!typed && newLogin === true) return true;
  if (typed && typeof saveKey === 'string') {
    const options = request.options;
    delete request.options;
    request.replace = JSON.parse(options).replace === true;
    request.options = await sealLogin(saveKey, request.origin, options);
    return pending === request;
  }
  finish(request, '!', 'Update AuthPass to save new logins from Chrome');
  notice = typed ? 'old-app-save' : 'old-app-new-login';
  await chrome.runtime.openOptionsPage();
  return false;
}

// Passkeys. Until the request went to AuthPass, Chrome can take over. After
// that only if AuthPass says so: silence could mean that it signed or saved.
let nextPasskey = { origin: '', at: 0 };
function pausePasskeys(origin) {
  nextPasskey = { origin, at: Date.now() + 1500 };
}

function passkeyTab(tab) {
  // The page may still be loading, unlike one with a form.
  return Boolean(tab && !tab.incognito && !tab.pendingUrl);
}

// Saving a new passkey can take minutes. Its website has to get to know it,
// also if the user looks at another tab meanwhile. AuthPass has asked the user,
// and the answer has nothing secret.
function createsPasskey(request) {
  return Boolean(request.host) && request.page?.name === 'passkey:create';
}

function askPasskey(page) {
  const { sender } = page;
  const kind = page.name.slice('passkey:'.length);
  let request;
  page.onMessage.addListener(async options => {
    // The page got its answer.
    if (options === 'done') return request ? finish(request, request.badge ?? '') : page.disconnect();
    if (request) return;
    const chromeContinues = () => {
      if (request && pending !== request) return;
      page.postMessage({ browser: true });
    };
    if (!passkeyTab(sender.tab) || !sender.tab.active || sender.frameId !== 0 || !sender.documentId ||
        sender.documentLifecycle !== 'active' || !sender.origin ||
        sender.origin !== eligibleOrigin(sender.url) || typeof options !== 'string' || pending) {
      return chromeContinues();
    }
    // This click was still meant for the window that just closed.
    if (nextPasskey.origin === sender.origin && Date.now() < nextPasskey.at) return page.disconnect();
    request = reserve(sender.tab);
    Object.assign(request, { passkey: true, origin: sender.origin, page });
    page.onDisconnect.addListener(() => finish(request));
    let signed, profile;
    try {
      const { chrome: preferred } = await passkeySettings();
      profile = await profileStore();
      if (!profile || preferred.includes(new URL(sender.origin).hostname) ||
          !await fieldAllowed(sender.origin) || !await samePage(request, sender)) return chromeContinues();
      await checking?.catch(() => {});
      const run = await runFor(request);
      if (pending !== request) return;
      checking = pairingStatus(profile, run);
      const status = await checking;
      if (!status.passkeys?.includes?.(kind)) {
        void learnPasskeys(status);
        return chromeContinues();
      }
      signed = await signedRequest(profile, 'passkey-' + kind, sender.origin, undefined, run, undefined, options);
      // The limit of the helper, for what Chrome makes of the message.
      if (bytes(JSON.stringify(signed)).length > 16 * 1024) return chromeContinues();
    } catch {
      return chromeContinues();
    }
    if (pending === request) sendPasskey(request, sender, profile, signed);
  });
}

// Still the same document, in front of the user as far as Chrome knows. The
// window can't have the focus, because AuthPass has it.
async function samePage(request, { documentId, origin }) {
  const tab = await chrome.tabs.get(request.tab.id);
  const frame = (await framesIn(tab)).find(it => it.frameId === 0);
  return pending === request && passkeyTab(tab) && (tab.active || createsPasskey(request)) &&
    frame?.documentId === documentId &&
    frame.documentLifecycle === 'active' && eligibleOrigin(frame.url) === origin;
}

function sendPasskey(request, sender, profile, signed) {
  // Closes the connection, which the page's side takes as a refusal.
  const refuse = () => finish(request);
  if (request.page.name === 'passkey:create') {
    // Saving can take minutes. The helper gives up shortly after this.
    clearTimeout(request.timer);
    request.timer = setTimeout(refuse, 15 * 60000);
  }
  const host = request.host = chrome.runtime.connectNative('app.authpass.demo');
  host.onDisconnect.addListener(() => {
    void chrome.runtime.lastError;
    if (!request.answered && pending === request) refuse();
  });
  host.onMessage.addListener(async reply => {
    if (pending !== request || request.answered) return;
    request.answered = true;
    try {
      const answer = await openReply(profile, signed, reply);
      if (answer.use === 'browser') {
        if (answer.always === true) await useChrome(new URL(request.origin).hostname, true).catch(() => {});
        if (pending === request) request.page.postMessage({ browser: true });
      } else if (typeof answer.response === 'string' && await fieldAllowed(request.origin) &&
          await samePage(request, sender)) {
        request.badge = '✓';
        request.page.postMessage({ response: answer.response });
      } else if (answer.error === 'InvalidStateError' && request.page.name === 'passkey:create') {
        // The website named this passkey itself, and the user saw that.
        request.page.postMessage({ registered: true });
      } else {
        refuse();
      }
    } catch {
      if (pending === request) refuse();
    }
  });
  host.postMessage(signed);
}

async function connect(request, step) {
  const { page } = request;
  const profile = request.profile ?? await profileStore();
  if (!profile) return unanswered(request);
  await checking?.catch(() => {});
  if (pending !== request) return;
  const above = request.chain.slice(1).map(({ origin }) => origin);
  const run = request.run ?? await runFor(request);
  if (pending !== request) return;
  const previous = request.follow && split.take(request.tab, request.origin, profile.app);
  // A new login already checked the status for this run. For other fills
  // an unavailable version just means using the original request format.
  if (previous?.nonce || versionSupport?.run !== run && !await manualVersion) {
    if (pending !== request) return;
    checking = pairingStatus(profile, run);
    const status = await checking.catch(() => null);
    if (previous?.nonce && status?.splitLogin === true) request.options = previous.nonce;
  }
  if (pending !== request) return;
  const nonce = step === 'username' && !above.length ? crypto.randomUUID() : undefined;
  const signed = await signedRequest(profile, step, request.origin, nonce, run,
    above.length ? above : undefined, request.options);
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
      // The same documents at the same addresses, from the form to the top.
      const chain = chainOf(await framesIn(current), request.chain[0].frameId);
      if (step === 'save-login' && answer.saved === true && Object.keys(answer).length === 1) {
        if (pending === request) page.postMessage({ saved: true });
        return;
      }
      if (step === 'save-login' && !request.replace) return finish(request);
      const expected = step === 'both' || step === 'save-login' ? ['username', 'password']
        : step === 'new-login' ? [...JSON.parse(request.options).username === '' ? ['username'] : [], 'password']
          : [step];
      if (pending !== request || !ready(current) ||
          JSON.stringify(chain) !== JSON.stringify(request.chain) ||
          Object.keys(answer).length !== expected.length ||
          !expected.every(key => typeof answer[key] === 'string') ||
          (step === 'code' && !/^\d{6,10}$/.test(answer.code))) return finish(request);
      if (nonce) request.first = { app: profile.app, username: answer.username, nonce };
      page.postMessage(answer);
    } catch {
      finish(request);
    }
  });
  host.postMessage(signed);
}

chrome.webNavigation.onBeforeNavigate.addListener(({ tabId, frameId, url }) => {
  if (frameId === 0) split.navigate(tabId, url);
  if (pending?.tab.id === tabId &&
      (frameId === 0 || pending.chain?.some(it => it.frameId === frameId))) finish(pending);
});
chrome.webNavigation.onCommitted.addListener(({ tabId, frameId, url, transitionQualifiers }) => {
  if (frameId === 0) split.navigate(tabId, url, transitionQualifiers);
});
chrome.tabs.onUpdated.addListener((id, change) => {
  if (change.url || change.discarded) split.navigate(id, change.url);
  // A passkey belongs to the document, which can change its address. Leaving
  // the document ends the request above.
  if (pending?.tab.id === id && !pending.passkey && (change.status === 'loading' || change.url)) finish(pending);
});
chrome.tabs.onActivated.addListener(({ tabId, windowId }) => {
  split.clear();
  if (pending?.tab.windowId === windowId && pending.tab.id !== tabId && !createsPasskey(pending)) finish(pending);
});
chrome.tabs.onReplaced.addListener((_, id) => {
  split.navigate(id);
  if (pending?.tab.id === id) finish(pending);
});
chrome.tabs.onRemoved.addListener(id => {
  split.navigate(id);
  if (pending?.tab.id === id) finish(pending);
});
