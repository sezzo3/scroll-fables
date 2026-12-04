#!/usr/bin/env python3
"""Check UI keys, formatting arguments and story/media IDs before building."""
import json
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
LANGUAGES = ('en', 'de', 'fr', 'it', 'es', 'zh-Hans', 'ar')


def load_json(name):
    def unique(pairs):
        result = dict(pairs)
        if len(result) != len(pairs):
            raise ValueError(f'{name}: duplicate JSON keys')
        return result
    return json.loads((ROOT / 'Resources' / name).read_text(), object_pairs_hook=unique)


def l10n_calls(source):
    """Yield (key, argument_count) for every L10n.t(...) call in `source`.

    Handles: keys with digits (hour_1), string interpolations \\(...), nested
    parens and commas inside string literals. Argument count = top-level
    commas after the key, i.e. the number of format arguments passed.
    """
    results = []
    for match in re.finditer(r'L10n\.t\(\s*"([a-z0-9_]+)"', source):
        key = match.group(1)
        depth = 1          # we are already inside L10n.t( …
        i = match.end()
        in_string = False
        commas = 0
        while i < len(source) and depth > 0:
            ch = source[i]
            if in_string:
                if ch == '\\':
                    i += 2
                    continue
                if ch == '"':
                    in_string = False
            else:
                if ch == '"':
                    in_string = True
                elif ch == '(':
                    depth += 1
                elif ch == ')':
                    depth -= 1
                    if depth == 0:
                        break
                elif ch == ',' and depth == 1:
                    commas += 1
            i += 1
        results.append((key, commas))
    return results


def check():
    errors = []
    roots = ('App', 'Data', 'Models', 'Services', 'Views')
    calls = set()
    for directory in roots:
        for file in (ROOT / directory).glob('*.swift'):
            calls.update(l10n_calls(file.read_text()))
    expected = {key for key, _ in calls}
    baseline = [f['id'] for f in load_json('fables.json')['fables']]
    if len(baseline) != len(set(baseline)) or not baseline or 'crow-pitcher' not in baseline:
        errors.append('The English catalogue has duplicate or missing IDs')
    for lang in LANGUAGES:
        try:
            strings = load_json(f'ui-strings.{lang}.json')
        except FileNotFoundError:
            errors.append(f'{lang}: UI dictionary missing')
        else:
            missing = expected - strings.keys()
            if missing:
                errors.append(f'{lang}: missing UI keys: {", ".join(sorted(missing))}')
            for key, count in calls:
                if key in strings and (not isinstance(strings[key], str)
                        or not strings[key].strip() or strings[key].count('%@') != count):
                    errors.append(f'{lang}: empty or misformatted UI string: {key}')
        catalogue = [f['id'] for f in load_json('fables.json' if lang == 'en' else f'fables.{lang}.json')['fables']]
        if catalogue != baseline:
            errors.append(f'{lang}: story IDs/order differ from English')
        directory = ROOT / 'narration' / ('' if lang == 'en' else lang)
        expected_audio = {f'{voice}-{key}.mp3' for voice in ('v1', 'v2') for key in baseline}
        actual_audio = {p.name for p in directory.glob('v[12]-*.mp3') if p.stat().st_size > 0}
        if actual_audio != expected_audio:
            errors.append(f'{lang}: missing audio {sorted(expected_audio - actual_audio)}; unexpected {sorted(actual_audio - expected_audio)}')
    for key in baseline:
        if not (ROOT / 'music' / f'{key}.mp3').is_file():
            errors.append(f'Missing background music: {key}')
    if errors:
        raise SystemExit('\n'.join(errors))
    print(f'{len(LANGUAGES)} languages, {len(expected)} UI keys, {len(baseline)} story IDs and {len(baseline) * len(LANGUAGES) * 2} recordings verified')


if __name__ == '__main__':
    check()
