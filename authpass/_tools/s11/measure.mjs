import { withChrome } from './chrome.mjs';
import { classify } from './forms.mjs';

// Fixed public sign-in landing pages. No user-supplied URLs or account data.
const pages = {
  GitHub: 'https://github.com/login',
  GitLab: 'https://gitlab.com/users/sign_in',
  Codeberg: 'https://codeberg.org/user/login',
  StackOverflow: 'https://stackoverflow.com/users/login',
  npm: 'https://www.npmjs.com/login',
  PyPI: 'https://pypi.org/account/login/',
  Docker: 'https://login.docker.com/',
  Atlassian: 'https://id.atlassian.com/login',
  JetBrains: 'https://account.jetbrains.com/login',
  Crowdin: 'https://crowdin.com/login',
  Google: 'https://accounts.google.com/',
  Microsoft: 'https://login.live.com/',
  Apple: 'https://account.apple.com/sign-in',
  Mozilla: 'https://accounts.firefox.com/',
  Dropbox: 'https://www.dropbox.com/login',
  Proton: 'https://account.proton.me/login',
  WordPress: 'https://wordpress.com/log-in',
  Wikipedia: 'https://en.wikipedia.org/wiki/Special:UserLogin',
  OpenStreetMap: 'https://www.openstreetmap.org/login',
  Reddit: 'https://www.reddit.com/login/',
};

const [executable, scratch] = process.argv.slice(2);
await withChrome(executable, scratch, async (snapshot, product) => {
  console.log(JSON.stringify({ product, date: new Date().toISOString().slice(0, 10) }));
  let observed = 0;
  for (const [site, url] of Object.entries(pages)) {
    try {
      const { error, frames, missed } = await snapshot(url);
      if (error) {
        console.log(JSON.stringify({ site, error }));
        continue;
      }
      const { status, loading } = frames[0];
      const groups = frames.flatMap(frame => frame.forms.map(form => ({
        ...form, ...classify(frame, form),
      })));
      console.log(JSON.stringify({ site, status, loading, missed, frames: frames.length, groups }));
      if (groups.length) observed++;
    } catch {
      console.log(JSON.stringify({ site, error: 'observation' }));
    }
  }
  if (!observed) process.exitCode = 1;
});
