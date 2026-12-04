import json
import re
import unittest
from html import unescape
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LANGUAGES = ('en', 'ar', 'de', 'es', 'fr', 'it', 'zh-Hans')
SECTIONS = {'privacy-policy': 3, 'terms-of-use': 4, 'gdpr-compliance': 1, 'family-children-policy': 5}


def unique_pairs(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError(f'Duplicate key: {key}')
        result[key] = value
    return result


def policy(language):
    return json.loads((ROOT / f'Resources/policies.{language}.json').read_text(), object_pairs_hook=unique_pairs)


class TestFinalPolicies(unittest.TestCase):
    def test_ota_disclosures_and_html_match(self):
        english = policy('en')
        for language in LANGUAGES:
            embedded = policy(language)
            self.assertEqual(set(embedded), set(SECTIONS))
            for kind, index in SECTIONS.items():
                with self.subTest(language=language, policy=kind):
                    sections = embedded[kind]['sections']
                    self.assertEqual(len(sections), len(english[kind]['sections']))
                    paragraph = sections[index]['body'].split('\n\n')[-1]
                    self.assertIn('Apple', paragraph)
                    self.assertIn('iCloud', paragraph)
                    self.assertIn('CloudKit', paragraph)
                    if language == 'en':
                        html = (ROOT / f'policies/{kind}.html').read_text()
                        paragraphs = [unescape(p) for p in re.findall(r'<p>(.*?)</p>', html)]
                        self.assertEqual(paragraphs.count(paragraph), 1)

    def test_specific_translation_regressions(self):
        targets = {'ar': ('الأستاذ', 'إعادة توجيه', 'وددون', 'إذا قست', 'نتحتفظ'),
                   'it': ('dati imprecisati',), 'de': ('Der Kauffach',), 'es': ('su Apple Account',)}
        for language, errors in targets.items():
            text = (ROOT / f'Resources/policies.{language}.json').read_text()
            for error in errors:
                self.assertNotIn(error, text)
