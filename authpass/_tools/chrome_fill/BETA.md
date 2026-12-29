# Try AuthPass browser autofill

## Windows desktop beta

Download the [latest Windows installer](https://data.authpass.app/data/artifacts/AuthPass-setup-latest.exe)
or [portable ZIP](https://data.authpass.app/data/artifacts/AuthPass-portable-latest.zip).
Use Windows 11 x64 with Windows Hello, a machine-wide stable browser
and a separate test user. The installer is unsigned, so SmartScreen shows
a warning. Choose **More info → Run anyway**. If you choose the ZIP,
extract the whole folder before opening AuthPass and keep it in place.

With a build that has the browser selector, choose Chrome, Microsoft Edge or
Brave. Earlier builds support Chrome only. Install the same AuthPass extension
from the Chrome Web Store in the chosen browser. Create a test database and save a login for
`https://web.authpass.app/autofill-test.html` with username
`sam@example.invalid` and a made-up password. Keep the database open.

Open **Settings → AutoFill** (**Preferences → Chrome autofill** in 1.10.0). Choose
**Pair browser** (formerly **Pair Chrome**) and **Compare codes** in the extension options.
If the codes match, select only the test database and approve with Windows Hello.
The extension then asks whether to show AuthPass in login fields on all
websites. Choose either. You can change it on the same page later.
Other HTTPS sites are allowed by default, so open the
[test page](https://web.authpass.app/autofill-test.html) and click AuthPass
in the browser toolbar. Verify `https://web.authpass.app` before choosing
the test login. Check both fields, then click **Clear fields**. With
AuthPass 2.0.0 and extension 0.8.0 or later, follow the link to the sign-up
form, create a login there and use it on the first page.

The links change with each build. Check the [installer version](https://data.authpass.app/data/artifacts/AuthPass-setup-latest.exe.txt)
or [portable version](https://data.authpass.app/data/artifacts/AuthPass-portable-latest.zip.txt)
and record the build you tested. Extension 0.6.0 or later needs
**1.10.0 build 2654** or later to pair. Extension 0.5.2 needs build 2608 to 2629.
Builds before 2608 ignore an extension that was installed by hand.
Disconnect the browser and remove the registration before switching copies.

## Local test kit

Use the supplied synthetic databases and the local sample page. Keep
personal passwords out of this private beta. You need Chrome Stable, Node
22 or later and OpenSSL on your PATH. Extract the whole kit to a writable
folder. Keep the app, launcher and extension together.

1. Open AuthPass from this kit. Use an Apple Silicon Mac with macOS 15+
   (with neither Touch ID nor a paired Apple Watch, AuthPass asks for the
   Mac password), or Windows 11 x64 with Windows
   Hello and machine-installed Chrome. The Windows build is unsigned.
   The local Mac build is signed but has not been notarized.
2. In a terminal in this folder, run `node sample.mjs`. Leave it running.
   It serves the sample page on this computer and opens an isolated
   Chrome profile. Use that window for the entire test.
3. In Chrome, enable Developer mode on the Extensions page. Choose
   **Load unpacked** and select the `extension` folder. Check the ID is
   `ihihmaghjcnhlgihikkiopeikigoicli`.
4. Open `personal.kdbx` with `sample-personal` and `work.kdbx` with
   `sample-work` in AuthPass. On Mac they are in `samples`. On Windows
   they are in `App/AuthPass/Resources`.
5. Open **Settings → AutoFill** and choose **Pair browser**. On
   Mac, choose **Test profile** the first time and select `demo-profile/NativeMessagingHosts`.
   On Windows this registers the helper for all Chrome profiles under
   your Windows account. Use a test user.
6. Open the extension options and choose **Compare
   codes**. If the codes differ, cancel. Otherwise select **Personal** in
   AuthPass, confirm the match and approve the system prompt. Choose
   **Not now** when the extension asks about login fields. Turn off
   **Fill logins on websites** for this sample-only test.
7. Click **Open test page** in the extension. In this kit it opens the
   local sample page. Click the AuthPass button
   inside an empty field or use Shift+Command+Y on Mac or Ctrl+Shift+Y on
   Windows. Verify the destination is `https://login.example.com:8443`
   and choose the personal login. Work accounts should be absent. The
   extension leaves the form on screen without submitting it.

## Use regular Google Chrome on Mac

The sample launcher uses its own profile. To connect regular Chrome instead,
skip the launcher. Keep using test accounts. If you already paired the test
profile, choose **Disconnect browser** and then **Remove registration** in
AuthPass first. Otherwise AuthPass keeps using the test profile's folder.

1. Keep the extracted folder in a stable location. Open the beta app and a
   sample database. Load the `extension` folder in regular Chrome as in step 3.
2. In **Settings → AutoFill → Pair browser**, choose
   **Google Chrome**. Press Shift-Command-G in the picker and enter
   `~/Library/Application Support/Google/Chrome`. Select `NativeMessagingHosts`,
   creating that folder there if necessary. Registration covers all regular
   Chrome profiles for this Mac user. Only the paired profile can request logins.
3. Compare the codes as in step 6. To test a compatible HTTPS sign-in page you control,
   add a matching test entry in the paired sample file. Other HTTPS sites
   are allowed by default, so click AuthPass in the Chrome toolbar.
   The local sample page works only in the launcher's test profile.
4. To undo, disconnect in AuthPass and choose **Remove registration**.
   AuthPass remembers the folder. Remove the extension in Chrome.
   Removing the helper alone leaves the pairing intact.

## Restart and update

Quit and reopen AuthPass. Reopen Personal from Recent. Chrome should be
paired and locked. Request a fill and cancel the system prompt. Both fields
should stay empty. Try again and approve.

For an extension-only update, close the sample page, replace the contents
of `extension` with the newer unpacked build in the same folder and reload
the extension in Chrome. Check the ID and version. If Chrome asks for
permissions, review them first. Restart AuthPass and repeat the lock test.
For a new desktop kit with new sample files, disconnect and remove the
old registration first, then pair again.

## Remove

In AuthPass choose **Disconnect browser**, then **Remove registration**.
Remove the extension in Chrome, close
the test browser, quit the app and discard this kit and its test profile.
If you report an issue, include the app and extension versions and the
step that failed. Omit passwords, codes and filled forms.
