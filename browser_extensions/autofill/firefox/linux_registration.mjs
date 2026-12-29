import assert from 'node:assert/strict';
import { lstatSync, readFileSync, unlinkSync } from 'node:fs';
import { isDeepStrictEqual } from 'node:util';

// Only for the disposable Linux account. Record which file the app created.
// A pre-existing file, even a dangling symlink, must stop the run.
export function watchRegistration(path, helper) {
  const stat = () => lstatSync(path, { throwIfNoEntry: false, bigint: true });
  assert(!stat(), 'Existing Firefox registration');
  const expected = {
    name: 'app.authpass.demo', description: 'AuthPass for Firefox', path: helper,
    type: 'stdio', allowed_extensions: ['autofill@authpass.app'],
  };
  let owned;
  function verify() {
    const file = stat();
    assert(file?.isFile() && file.uid === BigInt(process.getuid()) &&
      (!owned || (owned.dev === file.dev && owned.ino === file.ino && owned.ctimeNs === file.ctimeNs)),
      'Unexpected Firefox registration file');
    let data;
    try { data = JSON.parse(readFileSync(path)); } catch { throw Error('Unreadable Firefox registration'); }
    assert(isDeepStrictEqual(data, expected), 'Unexpected Firefox registration contents');
    owned = file;
  }
  return {
    verify,
    remove() {
      if (!stat()) return;
      // Startup can fail after registration but before the ready event.
      verify();
      unlinkSync(path);
    },
  };
}
