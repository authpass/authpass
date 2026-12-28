import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { readManifest, storeId } from './extension_key.mjs';

const usage = 'Usage: node release.mjs check ZIP | status | draft ZIP | submit --confirm-submit VERSION';

// Check the exact bytes that will be sent, using the same keyless package
// builder as CI. Keep upload credentials out of child processes.
function checkedPackage(path) {
  const zip = readFileSync(path);
  const scratch = mkdtempSync(join(dirname(resolve(path)), 'verify-'));
  try {
    const name = execFileSync(process.execPath, [join(import.meta.dirname, 'package.mjs'), scratch], {
      encoding: 'utf8', env: { PATH: process.env.PATH },
    }).trim();
    if (!zip.equals(readFileSync(join(scratch, name)))) {
      throw Error('ZIP differs from the current source package');
    }
    return zip;
  } finally {
    rmSync(scratch, { recursive: true, force: true });
  }
}

export async function release(args, env = process.env, send = fetch) {
  const [action, path] = args;
  const { version } = readManifest();
  const packaged = ['check', 'draft'].includes(action);
  if (action === 'submit') {
    if (args.length !== 3 || args[1] !== '--confirm-submit' || args[2] !== version) {
      throw Error(usage);
    }
  } else if (packaged ? args.length !== 2 || !path.trim() :
      action !== 'status' || args.length !== 1) {
    throw Error(usage);
  }
  const zip = packaged ? checkedPackage(path) : undefined;
  if (action === 'check') {
    return { storeId, version, sha256: createHash('sha256').update(zip).digest('hex') };
  }
  const { CWS_PUBLISHER_ID: publisher, CWS_ACCESS_TOKEN: token } = env;
  if (!publisher || !/^[a-zA-Z0-9_-]+$/.test(publisher) || !token || /\s/.test(token)) {
    throw Error('Set CWS_PUBLISHER_ID and CWS_ACCESS_TOKEN');
  }
  const name = 'publishers/' + publisher + '/items/' + storeId;
  async function request(method, body) {
    const upload = method === 'upload';
    const url = 'https://chromewebstore.googleapis.com/' +
      (upload ? 'upload/' : '') + 'v2/' + name + ':' + method + (upload ? '?uploadType=media' : '');
    const headers = { Authorization: 'Bearer ' + token };
    if (body) headers['Content-Type'] = upload ? 'application/zip' : 'application/json';
    // A timeout may mean Google has already accepted the change. Never
    // retry writes automatically or echo the request or raw response.
    const response = await send(url, {
      headers, method: body ? 'POST' : 'GET', body,
      redirect: 'error', signal: AbortSignal.timeout(60000),
    }).catch(() => { throw Error(method + ' failed. Check the dashboard before retrying.'); });
    if (!response.ok) throw Error(method + ' failed with HTTP ' + response.status);
    const data = await response.json().catch(() => null);
    if (data?.itemId !== storeId || data.name !== name) throw Error('Unexpected Web Store item');
    return data;
  }

  const status = await request('fetchStatus');
  const submitted = status.submittedItemRevisionStatus?.state;
  const uploading = ['IN_PROGRESS', 'UPLOAD_IN_PROGRESS'].includes(status.lastAsyncUploadState);
  if (action === 'status') {
    return {
      storeId, submitted, upload: status.lastAsyncUploadState,
      published: status.publishedItemRevisionStatus?.distributionChannels?.map(c => c.crxVersion),
    };
  }
  if (uploading || (submitted && !['REJECTED', 'CANCELLED'].includes(submitted))) {
    throw Error('Resolve the pending upload or submission in the dashboard first');
  }
  if (action === 'draft') {
    const result = await request('upload', zip);
    if (result.uploadState !== 'SUCCEEDED' || result.crxVersion !== version) {
      throw Error('Upload did not confirm this version. Check the dashboard.');
    }
    return { storeId, version, draft: true };
  }
  // Staged, so that an approved version waits until somebody publishes it.
  const { state } = await request('publish',
    JSON.stringify({ publishType: 'STAGED_PUBLISH', blockOnWarnings: true }));
  if (!['PENDING_REVIEW', 'STAGED'].includes(state)) {
    throw Error('Unexpected submission state. Check the dashboard before retrying.');
  }
  // Only a submission tells which version the draft had.
  const { submittedItemRevisionStatus: sent } = await request('fetchStatus');
  if (!sent?.distributionChannels?.length ||
      sent.distributionChannels.some(c => c.crxVersion !== version)) {
    throw Error('Submitted, but not confirmed as version ' + version + '. Check the dashboard.');
  }
  return { storeId, version, state };
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try {
    console.log(JSON.stringify(await release(process.argv.slice(2))));
  } catch (error) {
    console.error(error.message);
    process.exitCode = 1;
  }
}
