#!/usr/bin/env python3
"""Tests mac_autofill_texts.py. check-autofill-texts.sh runs it."""

import json
import plistlib
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import mac_autofill_texts

CANCEL = 'macAutofillWindowCancel'
SITE = 'macAutofillWindowSite'
FILL = 'macAutofillWindowFill'


class Texts(unittest.TestCase):
    def convert(self, **arbs):
        with tempfile.TemporaryDirectory() as folder:
            source, output = Path(folder, 'arb'), Path(folder, 'out')
            source.mkdir()
            Path(output, 'old.lproj').mkdir(parents=True)
            Path(output, 'old.lproj', 'Localizable.strings').write_bytes(plistlib.dumps({}))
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
            it={FILL: '  '},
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

    def test_ios_has_its_own_texts(self):
        with tempfile.TemporaryDirectory() as folder:
            mac_autofill_texts.main(Path(folder), prefix=mac_autofill_texts.IOS_PREFIX)
            texts = plistlib.loads(Path(folder, 'en.lproj', 'Localizable.strings').read_bytes())
        self.assertIn('iosAutofillWindowClose', texts)
        self.assertNotIn(CANCEL, texts)

    def test_warning_needs_a_review(self):
        arbs = {
            'en': {FILL: 'Fill', CANCEL: 'Cancel'},
            'de': {FILL: 'Ausfüllen', CANCEL: 'Trotzdem ausfüllen'},
        }
        self.assertEqual(self.convert(**arbs)['de'], {FILL: 'Ausfüllen', CANCEL: 'Cancel'})
        with mock.patch.object(mac_autofill_texts, 'REVIEWED', {'de'}):
            self.assertEqual(self.convert(**arbs)['de'], arbs['de'])

    def test_warning_keys_exist(self):
        english = mac_autofill_texts.texts(mac_autofill_texts.SOURCE / 'app_en.arb')
        self.assertLessEqual(mac_autofill_texts.WARNING, english.keys())


if __name__ == '__main__':
    unittest.main()
