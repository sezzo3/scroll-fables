"""Offline verification of the ASC signer using a disposable P-256 key."""
import base64
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch
from urllib.error import HTTPError
from urllib.request import Request

from asc_signing import make_token, open_asc


def decode(segment):
    return base64.urlsafe_b64decode(segment + '=' * (-len(segment) % 4))


class SigningTests(unittest.TestCase):
    def test_token_requests_refuse_other_hosts(self):
        for url in ('http://api.appstoreconnect.apple.com/', 'https://other.example/',
                    'https://api.appstoreconnect.apple.com:1337/'):
            with self.subTest(url=url), self.assertRaises(ValueError):
                open_asc(Request(url))

    def test_token_requests_never_follow_redirects(self):
        request = Request('https://api.appstoreconnect.apple.com/v1/apps',
                          headers={'Authorization': 'Bearer offline-fixture'})
        with patch('asc_signing.build_opener') as builder:
            open_asc(request, timeout=1)
        handler, = builder.call_args.args
        with self.assertRaises(HTTPError) as caught:
            handler.http_error_302(request, None, 302, 'Found', {'location': 'https://other.example/'})
        caught.exception.close()
        builder.return_value.open.assert_called_once_with(request, timeout=1)

    def test_token_verifies_and_writes_no_signing_artifacts(self):
        with tempfile.TemporaryDirectory() as d:
            path = Path(d)
            private = path / 'private.p8'
            public = path / 'public.pem'
            subprocess.run(['openssl', 'ecparam', '-name', 'prime256v1', '-genkey', '-noout', '-out', private], check=True)
            private.chmod(0o600)
            subprocess.run(['openssl', 'pkey', '-in', private, '-pubout', '-out', public], check=True)
            header, payload, raw = make_token('issuer', 'key', private).split('.')
            self.assertEqual(json.loads(decode(header)), {'alg': 'ES256', 'kid': 'key', 'typ': 'JWT'})
            claims = json.loads(decode(payload))
            self.assertEqual(claims['iss'], 'issuer')
            self.assertEqual(claims['aud'], 'appstoreconnect-v1')
            self.assertLessEqual(claims['exp'] - claims['iat'], 1200)
            self.assertCountEqual(list(path.iterdir()), [private, public])
            raw = decode(raw)
            self.assertEqual(len(raw), 64)

            def asn_integer(chunk):
                n = chunk.lstrip(b'\0') or b'\0'
                if n[0] & 128:
                    n = b'\0' + n
                return bytes([2, len(n)]) + n

            ints = asn_integer(raw[:32]) + asn_integer(raw[32:])
            signature = path / 'signature.der'
            signature.write_bytes(bytes([48, len(ints)]) + ints)
            subprocess.run(['openssl', 'dgst', '-sha256', '-verify', public, '-signature', signature],
                           input=f'{header}.{payload}'.encode(), check=True, capture_output=True)
            private.chmod(0o644)
            with self.assertRaises(PermissionError):
                make_token('issuer', 'key', private)


if __name__ == '__main__':
    unittest.main()
