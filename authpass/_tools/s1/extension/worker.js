function ping() {
  const port = chrome.runtime.connectNative("app.authpass.s1");
  let done = false;
  function finish(result) {
    if (done) return;
    done = true;
    clearTimeout(deadline);
    console.log("AuthPass S1 " + result);
    chrome.action.setBadgeText({ text: result === "pong" ? "PONG" : "ERR" });
    port.disconnect();
  }
  const deadline = setTimeout(() => finish("timeout"), 7000);
  port.onDisconnect.addListener(() => finish(chrome.runtime.lastError?.message || "EOF"));
  port.onMessage.addListener(reply => finish(reply));
  port.postMessage("ping");
}

chrome.runtime.onInstalled.addListener(ping);
chrome.runtime.onStartup.addListener(ping);
chrome.action.onClicked.addListener(ping);
