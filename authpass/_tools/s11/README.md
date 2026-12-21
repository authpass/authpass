# S11 · What Chrome can recognize before anyone types

**Five of the twelve recognizable first steps asked only for a username.**
Offer an explicit username on its own. Requiring a password on the same
screen would miss all five. Ask again on the next step until
[S12](../../../docs/agent-access/design.md#platform-spikes) establishes
whether the two steps belong to the same login.

## What we observed

On 2026-12-21 we opened 20 public sign-in pages in headless Chrome for
Testing 159.0.8154.112 on Apple Silicon. Each visit used a new browser
context. We took one snapshot 3.5 seconds after navigation, without
clicking, entering data, solving challenges or submitting anything.
Two passes agreed on the first steps. The second also examined open
shadow roots and distinguished email from username autocomplete tokens.

| First visible step | Pages | Sites |
|---|---:|---|
| Explicit username and password | 3 | GitHub, PyPI, Wikipedia |
| Password and an input whose name or ID suggests a login | 3 | Codeberg, Crowdin, OpenStreetMap |
| Password and an email input without a login autocomplete token | 1 | Stack Overflow |
| Explicit username only | 5 | Atlassian, Dropbox, Google, Microsoft, Proton |
| No recognized field at snapshot time | 5 | Apple, Docker, JetBrains, Mozilla, Reddit |
| HTTP 403 | 3 | GitLab, npm, WordPress |

Each of the 12 recognized pages yielded one candidate group. The eight
remaining visits are inconclusive. The sample favors developer services
and identity providers and cannot estimate the fraction of all logins
that would work. We measured the first screen only.

## What the rules would do

All 12 groups were in HTTPS top-level documents. Eleven declared a
same-origin POST. Atlassian omitted the method on its username step.
We saw zero explicit GETs, cross-origin submissions or frame-only logins
among these 12. The second run inspected 45 documents including frames
and reported no frame inspection errors.

| Form policy | Allow | Confirm | Exclude |
|---|---:|---:|---:|
| [Human, P23](../../../docs/agent-access/autofill-and-save.md#what-a-persons-fill-checks-p23) | 12 | 0 | 0 |
| [Agent, Mode A](../../../docs/agent-access/mode-a-trusted-fill.md#one-fill-end-to-end) | 11 | 0 | 1 |

These are **form checks only**. Even where a password is recognizable,
four of seven password screens lack an explicit username token. Test
whether a unique email or login-like text field in the same form can
complete those pairs. Keep weak hints separate from explicit usernames.
An email box alone can be a newsletter subscription.

We cannot tell whether JavaScript intercepts a submission or uses
`fetch`. A missing method [defaults to GET](https://html.spec.whatwg.org/multipage/form-control-infrastructure.html#attr-fs-method)
if the browser submits the form. The probe never assumes a script will
intercept it. P23 permits a missing method and warns on explicit GET.
The agent estimate requires a declared same-origin HTTPS POST. Keep the
script question open for controlled sites with test accounts.

## What to carry over to Android

Replay the same field combinations as Android `AssistStructure` tests.
With the plugin at `24bf2c5`, the service normally suppresses suggestions
without a password. It also checks Android text variations as bit flags.
Ordinary web text and web email both contain the password bit. Compare
the [class and variation](https://developer.android.com/reference/android/text/InputType)
separately before deciding whether a password exists.

For a username-only step, limit the offer and result to a single focused,
visible, enabled text field explicitly marked as a username. Test an
unrelated sibling email, conflicting hints and the next password step.
The desktop observations cannot establish which hints an Android browser
forwards. Verify that separately on device. Keep Android's requester and
document checks independent of Chrome's form policy.

## Reproduce

Run in this directory with Node 22 or later. Set `out` to an existing
absolute session scratch directory. The Chrome download below is for
Apple Silicon. The first command using Node runs only loopback fixtures.
The second visits the fixed [sample](measure.mjs) and emits JSON lines.

```sh
curl -fsSL https://storage.googleapis.com/chrome-for-testing-public/159.0.8154.112/mac-arm64/chrome-mac-arm64.zip -o "$out/chrome.zip"
ditto -x -k "$out/chrome.zip" "$out"
chrome="$out/chrome-mac-arm64/Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing"
node check.mjs "$chrome" "$out"
node measure.mjs "$chrome" "$out" > "$out/sample.jsonl"
```

[Chrome](chrome.mjs) runs with a temporary profile and private debugging
pipe. The [observer](forms.mjs) runs in an isolated world. It reads field
metadata and returns categories, never field values, markup or action
URLs. A group is one form owner or the unowned inputs of one document
or shadow root. We check enabled submit buttons including external form
owners and image buttons, falling back to the form when none exist.
The strictest observed route wins. Invalid methods get the GET warning.
We exclude dialog and unsupported actions, new-password forms and
standalone codes from the login estimate.

Visibility is local to each document. The probe cannot assess occlusion,
closed shadow roots, delayed fields, subsequent navigation or whether
the user would choose a particular submit button. It grants no access to
accounts and is never part of a production fill decision.
