#!/usr/bin/env python3
"""Turns lib/l10n/app_*.arb into the texts of an Apple AutoFill extension.

    _tools/mac_autofill_texts.py <resources directory> [ios]

Xcode runs this for every build of the extension. It cannot use the Dart
translations, because its window appears before Dart runs. Only keys which start
with macAutofillWindow are used, or iosAutofillWindow for iOS. Placeholders such as {site} stay as they are,
AutofillText.swift fills them in.
"""

import json
import plistlib
import re
import shutil
import sys
from pathlib import Path

PREFIX = 'macAutofillWindow'
IOS_PREFIX = 'iosAutofillWindow'
SOURCE = Path(__file__).resolve().parent.parent / 'lib' / 'l10n'
# Apple tells the two scripts of Chinese apart, not the regions.
APPLE_NAMES = {'zh': 'zh-Hans', 'zh_TW': 'zh-Hant'}
# The warning before a password is filled into another site. A translation with the
# two buttons swapped would fill it when the user cancels, and Crowdin publishes
# without a review. So these stay English until someone who speaks the language has
# checked them and added its locale, such as 'de', to REVIEWED.
WARNING = {
    PREFIX + name for name in ('OtherSiteTitle', 'OtherSite', 'OtherSiteCode', 'FillAnyway', 'Cancel')
}
REVIEWED = set()


def texts(path, prefix=PREFIX):
    arb = json.loads(path.read_text(encoding='utf-8'))
    return {key: text for key, text in arb.items() if key.startswith(prefix) and text.strip()}


def placeholders(text):
    return sorted(set(re.findall(r'\{(\w+)\}', text)))


def main(output, source=SOURCE, prefix=PREFIX):
    english = texts(source / 'app_en.arb', prefix)
    if not english:
        sys.exit(f'no {prefix} texts in app_en.arb')
    for old in output.glob('*.lproj'):
        shutil.rmtree(old)
    for path in sorted(source.glob('app_*.arb')):
        locale = path.stem.removeprefix('app_')
        translated = {}
        for key, text in texts(path, prefix).items():
            if key not in english:
                continue
            if key in WARNING and locale != 'en' and locale not in REVIEWED:
                print(f'note: {path.name}: {key} is not reviewed, using English')
                continue
            if placeholders(text) != placeholders(english[key]):
                print(f'warning: {path.name}: {key} has other placeholders, using English')
                continue
            translated[key] = text
        # Without any translation, macOS should try the user's next language.
        if not translated:
            continue
        folder = output / f"{APPLE_NAMES.get(locale, locale.replace('_', '-'))}.lproj"
        folder.mkdir(parents=True)
        (folder / 'Localizable.strings').write_bytes(plistlib.dumps(english | translated))


if __name__ == '__main__':
    if len(sys.argv) != 2 and sys.argv[2:] != ['ios']:
        sys.exit(__doc__)
    main(Path(sys.argv[1]), prefix=IOS_PREFIX if sys.argv[2:] else PREFIX)
