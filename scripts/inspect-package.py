"""Verify the inner ZIP and evidence without extracting or loading any binary."""
import hashlib
import json
import sys
import zipfile
from pathlib import Path

PREFIX = 'hadoop-native-3.4.2-windows-x64/'
FILES = {'bin/hadoop.dll', 'bin/winutils.exe', 'LICENSE', 'NOTICE', 'BUILD_INFO.json',
         'SOURCE_PROVENANCE.json', 'SHA256SUMS.txt'}


def check(ok, msg):
    if not ok:
        raise ValueError(msg)


def digest(data):
    return hashlib.sha256(data).hexdigest()


def inspect(path, repo, commit, run, attempt, evidence):
    with zipfile.ZipFile(path) as z:
        names = [i.filename for i in z.infolist() if not i.is_dir()]
        check(sorted(names) == sorted(PREFIX + f for f in FILES), 'unexpected archive files')
        check(all(i.filename in (PREFIX, PREFIX + 'bin/') for i in z.infolist() if i.is_dir()), 'directory')
        check(sum(i.file_size for i in z.infolist()) < 16 * 1024**2, 'size')
        contents = {f: z.read(PREFIX + f) for f in FILES}
    expected = sorted(digest(b) + '  ' + f for f, b in contents.items() if f != 'SHA256SUMS.txt')
    check(expected == sorted(contents['SHA256SUMS.txt'].decode('ascii').splitlines()), 'SHA256SUMS')
    info = json.loads(contents['BUILD_INFO.json'])
    source = json.loads(contents['SOURCE_PROVENANCE.json'])
    check(source == info['source'] and source['apache_commit'] == '84e8b89ee2ebe6923691205b9e171badde7a495c'
          and source['version'] == '3.4.2', 'source')
    check(source['sha512'] == '2b439bf16fb4bcd21620c1c429a57a6d553cf3346184fd72539ffe4c0ece53522c1beb0e15a68f26d464a45a7a77fd75709d02023f2d53c01bd3be7d420e6357'
          and source['signing_fingerprint'] == '02085AFB652F796A3B01D11FD737A6F52281FA98'
          and [p['sha256'] for p in source['patches']] == ['b20f06ff95d763012f9a563fd37eeeb10dd01ced9d7432f9d2a757c215be139f'], 'source pins')
    check((repo, commit, run, attempt) == tuple(info[k] for k in ('repository','commit','run_id','attempt')),
          'wrong workflow')
    for f in ('winutils.exe', 'hadoop.dll'):
        check(digest(contents['bin/' + f]) == info['binaries_sha256'][f].lower(), f)
    check({'jni.log', 'winutils.log', 'maven.log', 'source.log'} <= info['evidence'].keys(), 'logs')
    for name, value in info['evidence'].items():
        check(Path(name).name == name and ':' not in name and '\\' not in name, 'evidence path')
        check(digest((Path(evidence) / name).read_bytes()) == value.lower(), name)
    print('Internal hashes and run metadata consistent. Confirm origin separately.')
    print(json.dumps(info, indent=2))


if __name__ == '__main__':
    inspect(*sys.argv[1:])
