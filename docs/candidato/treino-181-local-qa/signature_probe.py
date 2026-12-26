#!/usr/bin/env python3
"""Disposable local signing probe. No actual app, credentials, or network."""
import argparse
import hashlib
from pathlib import Path
import subprocess
import tempfile


def execute(args, expect=True):
    result = subprocess.run([str(x) for x in args], stdout=subprocess.PIPE,
                            stderr=subprocess.PIPE, check=False, timeout=60)
    if (result.returncode == 0) != expect:
        raise RuntimeError('Unexpected probe result for ' + Path(str(args[0])).name)
    return result.stdout


def main():
    p = argparse.ArgumentParser()
    for name in ('aapt2', 'android-jar', 'apksigner', 'apksig-jar', 'java', 'keytool'):
        p.add_argument('--'+name, required=True)
    args = p.parse_args()
    with tempfile.TemporaryDirectory(prefix='treino-qa-signature-') as d:
        root = Path(d)
        manifest = root / 'AndroidManifest.xml'
        manifest.write_text('<manifest xmlns:android="http://schemas.android.com/apk/res/android" '
                            'package="local.qa.signatureprobe"><application android:allowBackup="false"/>'
                            '</manifest>')
        unsigned = root / 'unsigned.apk'
        execute([args.aapt2, 'link', '-I', args.android_jar, '--manifest', manifest,
                 '--min-sdk-version', '26', '--target-sdk-version', '35', '-o', unsigned])

        keys = []
        for index in range(2):
            ks = root / f'fake-{index}.jks'
            execute([args.keytool, '-genkeypair', '-keystore', ks, '-storetype', 'JKS',
                     '-storepass', 'android', '-keypass', 'android', '-alias', 'fixture',
                     '-keyalg', 'RSA', '-keysize', '2048', '-validity', '1', '-dname',
                     'CN=Android Debug,O=Disposable Probe,C=US'])
            keys.append(ks)
        expected = hashlib.sha256(execute([args.keytool, '-exportcert', '-keystore', keys[0],
                                           '-storepass', 'android', '-alias', 'fixture'])).hexdigest()
        signer = [args.apksigner, 'sign', '--v1-signing-enabled', 'false',
                  '--v2-signing-enabled', 'true', '--v3-signing-enabled', 'false',
                  '--v4-signing-enabled', 'false']
        def credentials(key):
            return ['--ks', key, '--ks-key-alias', 'fixture',
                    '--ks-pass', 'pass:android', '--key-pass', 'pass:android']
        verified = root / 'verified.apk'
        other = root / 'other.apk'
        multiple = root / 'multiple.apk'
        execute(signer + credentials(keys[0]) + ['--out', verified, unsigned])
        execute(signer + credentials(keys[1]) + ['--out', other, unsigned])
        execute(signer + credentials(keys[0]) + ['--next-signer'] + credentials(keys[1])
                + ['--out', multiple, unsigned])
        verifier = Path(__file__).with_name('VerifyLocalQaSignature.java')
        for apk, allowed in ((verified, True), (other, False), (multiple, False), (unsigned, False)):
            execute([args.java, '-cp', args.apksig_jar, verifier, apk, expected], expect=allowed)
        execute([args.apksigner, 'verify', verified])
        print('PASS: real synthetic v2 signed APK accepted; wrong same-DN key, two signers and unsigned rejected')


if __name__ == '__main__':
    main()
