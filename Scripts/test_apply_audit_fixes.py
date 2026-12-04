"""Test the production catalogue writer without touching shipped resources."""
import fcntl
import json
from pathlib import Path
from stat import S_IMODE
import tempfile
import unittest
from unittest.mock import patch

from apply_audit_fixes import apply, write_catalogue


class SafeAuditFixesTests(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.path = Path(scratch.name) / 'fables.json'
        self.original = b'{"fables":[{"id":"boy-wolf","body":["Sickles clattered."]}]}\n'
        self.path.write_bytes(self.original)
        self.path.chmod(0o640)
        self.updated = {'fables': [{'id': 'boy-wolf', 'body': ['Rakes clattered.']}]}

    def test_backup_contains_exact_previous_bytes(self):
        previous_inode = self.path.stat().st_ino
        backup = write_catalogue(self.path, self.original, self.updated)
        self.assertEqual(backup.read_bytes(), self.original)
        self.assertEqual(json.loads(self.path.read_bytes()), self.updated)
        self.assertEqual(S_IMODE(self.path.stat().st_mode), 0o640)
        self.assertNotEqual(self.path.stat().st_ino, previous_inode)

    def test_invalid_update_is_not_written(self):
        invalid = {'fables': [{'id': 'boy-wolf', 'body': []}]}
        with self.assertRaises(ValueError):
            write_catalogue(self.path, self.original, invalid)
        self.assertEqual(self.path.read_bytes(), self.original)
        self.assertEqual(list(self.path.parent.iterdir()), [self.path])

    def test_duplicate_json_keys_are_rejected_without_losing_data(self):
        duplicate = self.original.replace(b'{"fables"', b'{"metadata":1,"metadata":2,"fables"', 1)
        self.path.write_bytes(duplicate)
        with self.assertRaisesRegex(ValueError, 'Duplicate JSON key: metadata'):
            write_catalogue(self.path, duplicate, self.updated)
        self.assertEqual(self.path.read_bytes(), duplicate)
        self.assertEqual(list(self.path.parent.iterdir()), [self.path])

    def test_replace_failure_preserves_original_and_removes_temporary_file(self):
        with patch('apply_audit_fixes.os.replace', side_effect=OSError('simulated failure')):
            with self.assertRaises(OSError):
                write_catalogue(self.path, self.original, self.updated)
        self.assertEqual(self.path.read_bytes(), self.original)
        entries = list(self.path.parent.iterdir())
        self.assertEqual(len(entries), 2)
        self.assertEqual(next(p for p in entries if p != self.path).read_bytes(), self.original)

    def test_concurrent_edit_is_not_overwritten(self):
        other = self.original.replace(b'Sickles', b'Shovels')
        self.path.write_bytes(other)
        with self.assertRaises(RuntimeError):
            write_catalogue(self.path, self.original, self.updated)
        self.assertEqual(self.path.read_bytes(), other)

    def test_duplicate_source_match_aborts_without_writing(self):
        duplicate = self.original.replace(b'Sickles clattered.', b'Sickles clattered. Sickles clattered.')
        self.path.write_bytes(duplicate)
        with self.assertRaisesRegex(ValueError, 'sickles->rakes'):
            apply(self.path)
        self.assertEqual(self.path.read_bytes(), duplicate)
        self.assertFalse(list(self.path.parent.glob('*.bak.*')))

    def test_missing_source_match_aborts_without_writing(self):
        absent = self.original.replace(b'Sickles clattered.', b'No expected phrase here.')
        self.path.write_bytes(absent)
        with self.assertRaisesRegex(ValueError, 'sickles->rakes'):
            apply(self.path)
        self.assertEqual(self.path.read_bytes(), absent)
        self.assertFalse(list(self.path.parent.glob('*.bak.*')))

    def test_competing_audit_writer_fails_before_reading(self):
        lock_path = self.path.with_name(f'.{self.path.name}.audit-lock')
        with lock_path.open('x') as lock:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            with self.assertRaisesRegex(RuntimeError, 'Another audit rewrite'):
                apply(self.path)
        self.assertEqual(self.path.read_bytes(), self.original)
        self.assertFalse(list(self.path.parent.glob('*.bak.*')))


if __name__ == '__main__':
    unittest.main()
