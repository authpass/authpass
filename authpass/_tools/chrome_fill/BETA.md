# Try AuthPass for Chrome

Use the supplied synthetic databases and the local sample page. Keep
personal passwords out of this private beta. You need Chrome Stable, Node
22 or later and OpenSSL on your PATH. Extract the whole kit to a writable
folder. Keep the app, launcher and extension together.

1. Open AuthPass from this kit. Use an Apple Silicon Mac with macOS 15+
   and Touch ID or a paired Apple Watch, or Windows 11 x64 with Windows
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
5. In **Preferences → Chrome autofill**, choose **Register helper**. On
   Mac, select `demo-profile/NativeMessagingHosts`. On Windows this registers
   the helper for your Windows user across Chrome profiles. Use a test user.
6. Choose **Pair Chrome**. Open the extension options and choose **Compare
   codes**. If the codes differ, cancel. Otherwise select **Personal** in
   AuthPass, confirm the match and approve the system prompt. Keep other
   HTTPS sites disabled.
7. Click **Open sample sign-in** in the extension. Click the AuthPass button
   inside an empty field or use Shift+Command+Y on Mac or Ctrl+Shift+Y on
   Windows. Verify the destination is `https://login.example.com:8443`
   and choose the personal login. Work accounts should be absent. The
   extension leaves the form on screen without submitting it.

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

In AuthPass choose **Disconnect Chrome**, then **Remove registration**.
On Mac choose the same folder again. Remove the extension in Chrome, close
the test browser, quit the app and discard this kit and its test profile.
If you report an issue, include the app and extension versions and the
step that failed. Omit passwords, codes and filled forms.
