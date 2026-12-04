"""Create a short-lived App Store Connect token without signing files."""
import base64
import json
import os
from pathlib import Path
import stat
import subprocess
import sys
import time
from urllib.error import HTTPError
from urllib.parse import urlsplit
from urllib.request import HTTPRedirectHandler, build_opener


def _b64(value):
    return base64.urlsafe_b64encode(value).rstrip(b'=').decode('ascii')


def _raw_es256(signature):
    # P-256 DER SEQUENCE and INTEGER lengths always fit in one octet.
    if len(signature) < 8 or signature[0] != 0x30 or signature[1] != len(signature) - 2:
        raise ValueError('Invalid ES256 signature sequence')
    offset = 2
    values = []
    for _ in range(2):
        if offset + 2 > len(signature) or signature[offset] != 0x02:
            raise ValueError('Invalid ES256 signature integer')
        size = signature[offset + 1]
        begin = offset + 2
        offset = begin + size
        if not (1 <= size <= 33) or offset > len(signature) or signature[begin] & 0x80:
            raise ValueError('Invalid ES256 signature integer length or sign')
        value = int.from_bytes(signature[begin:offset], 'big')
        if not 0 < value < 1 << 256:
            raise ValueError('Invalid ES256 signature integer value')
        values.append(value.to_bytes(32, 'big'))
    if offset != len(signature):
        raise ValueError('Unexpected data in ES256 signature')
    return b''.join(values)


def make_token(issuer, key_id, private_key):
    key = Path(private_key)
    info = key.lstat()
    if not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o077:
        raise PermissionError('ASC signing key must be a regular owner-only file')
    now = int(time.time())
    header = {'alg': 'ES256', 'kid': key_id, 'typ': 'JWT'}
    claims = {'iss': issuer, 'iat': now - 30, 'exp': now + 900, 'aud': 'appstoreconnect-v1'}
    unsigned = '.'.join(_b64(json.dumps(obj, separators=(',', ':')).encode()) for obj in (header, claims))
    signature = subprocess.run(['openssl', 'dgst', '-sha256', '-sign', str(key)],
                               input=unsigned.encode('ascii'), stdout=subprocess.PIPE, check=True).stdout
    return f'{unsigned}.{_b64(_raw_es256(signature))}'


def open_asc(request, timeout=60):
    """Open an authenticated request only against Apple's exact API origin."""
    target = urlsplit(request.full_url)
    if target.scheme != 'https' or target.netloc not in (
            'api.appstoreconnect.apple.com', 'api.appstoreconnect.apple.com:443'):
        raise ValueError('Unexpected App Store Connect API origin')
    return build_opener(_NoRedirect()).open(request, timeout=timeout)


class _NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, request, fp, code, message, headers, newurl):
        # The default handler copies Authorization on some redirects. Make
        # 30x a hard HTTP error rather than sending the bearer anywhere else.
        raise HTTPError(request.full_url, code, 'App Store Connect redirect refused', headers, fp)


if __name__ == '__main__':
    # Use from a pipe or command substitution. Never redirect to a file.
    print(make_token(*sys.argv[1:]))
