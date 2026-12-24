#!/usr/bin/env python3
"""Tests mac_autofill_texts.py. test-macos-autofill.sh runs it."""

import json
import plistlib
import tempfile
import unittest
from pathlib import Path

import mac_autofill_texts

SITE = 'macAutofillWindowSite'
FILL = 'macAutofillWindowFill'


class Texts(unittest.TestCase):
    def convert(self, **arbs):
        with tempfile.TemporaryDirectory() as folder:
            source, output = Path(folder, 'arb'), Path(folder, 'out')
            source.mkdir()
            Path(output, 'old.lproj').mkdir(parents=True)
            for locale, texts in arbs.items():
                Path(source, f'app_{locale}.arb').write_text(json.dumps(texts), encoding='utf-8')
            mac_autofill_texts.main(output, source)
            return {
                path.parent.stem: plistlib.loads(path.read_bytes())
                for path in output.glob('*/*.strings')
            }

    def test_translations(self):
        english = {FILL: 'Fill', SITE: 'For {site}', '@' + FILL: {}, 'other': 'x'}
        result = self.convert(
            en=english,
            de={FILL: 'Ausfüllen', SITE: 'Für alle'},
            fr={FILL: '', 'other': 'y'},
            pt_BR={SITE: '{site}: senhas'},
            zh={FILL: '填充'},
            zh_TW={FILL: '填入'},
        )
        self.assertEqual(result, {
            'en': {FILL: 'Fill', SITE: 'For {site}'},
            # A translation which lost the name of the site is not used.
            'de': {FILL: 'Ausfüllen', SITE: 'For {site}'},
            'pt-BR': {FILL: 'Fill', SITE: '{site}: senhas'},
            'zh-Hans': {FILL: '填充', SITE: 'For {site}'},
            'zh-Hant': {FILL: '填入', SITE: 'For {site}'},
        })


if __name__ == '__main__':
    unittest.main()
