# Rebuild AuthPass for Firefox

Extract the source archive. In the directory containing LICENSE, use Python
3.10+ and Node.js 22.16+ on Linux or macOS with an unused output path.

```sh
python3 browser_extensions/autofill/firefox/release.py output
```

No downloads or dependencies are needed beyond those two runtimes.
The script prints SHA-256 digests for the unsigned extension ZIP and
the reviewer source ZIP. Compare the first ZIP with the submission.
The directory `output/extension` holds its unpacked contents.

The packager copies artwork, styles, HTML and the content script. It
adapts the shared form inspector's autocomplete reader for Firefox.
It wraps the background and options scripts with the shared origin
and pairing code, including the comparison function and site controls on
the options page. It packages the shared field button with an embedded
icon and the Firefox click handler. It uses no minifier or remote code. The native application is
a separate install and is not part of either ZIP.
