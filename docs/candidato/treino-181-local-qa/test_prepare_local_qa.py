"""Negative tests of the release gate; no Android/Flutter runtime or APK."""
import unittest
import xml.etree.ElementTree as ET

from prepare_local_qa import ANDROID, APP_ID, LABEL, NATIVE_NAMESPACE, verify_manifest, verify_signer


def valid():
    return ET.fromstring(f'''<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="{APP_ID}">
      <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
      <application android:label="{LABEL}" android:allowBackup="false"
          android:fullBackupContent="false" android:debuggable="false">
        <activity android:name="{NATIVE_NAMESPACE}MainActivity" android:exported="true">
          <intent-filter><action android:name="android.intent.action.MAIN"/>
            <category android:name="android.intent.category.LAUNCHER"/></intent-filter>
        </activity>
        <receiver android:name="{NATIVE_NAMESPACE}RestAlarmReceiver" android:exported="false"/>
        <provider android:name="androidx.startup.InitializationProvider"
            android:authorities="{APP_ID}.androidx-startup" android:exported="false"/>
      </application>
    </manifest>''')


def check(root):
    verify_manifest(ET.tostring(root, encoding='unicode'))


class ManifestGate(unittest.TestCase):
    def test_valid(self):
        check(valid())

    def test_backup_restore_rejected(self):
        for attr, value in [('allowBackup', 'true'), ('fullBackupContent', '@xml/backup'),
                            ('dataExtractionRules', '@xml/data_rules')]:
            with self.subTest(attr=attr):
                m = valid()
                m.find('application').set(ANDROID+attr, value)
                with self.assertRaises(RuntimeError):
                    check(m)

    def test_unknown_activity_and_provider_rejected(self):
        for tag, name, exported in [
            ('activity', 'other.ExportActivity', 'true'),
            ('activity', 'other.HiddenActivity', 'false'),
            ('activity-alias', 'other.Alias', 'true'),
            ('provider', 'other.Provider', 'false'),
        ]:
            with self.subTest(name=name):
                m = valid()
                ET.SubElement(m.find('application'), tag,
                              {ANDROID+'name': name, ANDROID+'exported': exported})
                with self.assertRaises(RuntimeError):
                    check(m)

    def test_unreviewed_permissions_rejected(self):
        for name in ['android.permission.READ_CONTACTS', 'android.permission.INTERNET',
                     'android.permission.REQUEST_INSTALL_PACKAGES']:
            for tag in ['uses-permission', 'uses-permission-sdk-23']:
                with self.subTest(name=name, tag=tag):
                    m = valid()
                    ET.SubElement(m, tag, {ANDROID+'name': name})
                    with self.assertRaises(RuntimeError):
                        check(m)

    def test_external_entry_and_duplicate_rejected(self):
        for tag, name in [('category', 'android.intent.category.BROWSABLE'),
                          ('action', 'android.intent.action.VIEW'),
                          ('data', 'fake')]:
            with self.subTest(tag=tag):
                m = valid()
                ET.SubElement(m.find('.//intent-filter'), tag, {ANDROID+'name': name})
                with self.assertRaises(RuntimeError):
                    check(m)
        m = valid()
        ET.SubElement(m.find('application/activity'), 'intent-filter')
        with self.assertRaises(RuntimeError):
            check(m)

    def test_provider_grant_rejected(self):
        m = valid()
        m.find('application/provider').set(ANDROID+'grantUriPermissions', 'true')
        with self.assertRaises(RuntimeError):
            check(m)


class SignerGate(unittest.TestCase):
    def test_exact_one_disposable_fingerprint(self):
        expected = 'a' * 64
        good = ('Signer #1 certificate DN: CN=Android Debug\n'
                'Signer #1 certificate SHA-256 digest: ' + expected + '\n')
        verify_signer(good, expected)
        for certs, wanted in [
            (good, 'b' * 64),
            (good + 'Signer #2 certificate SHA-256 digest: ' + expected + '\n', expected),
            ('Signer #1 certificate DN: CN=Android Debug\n', expected),
            (good, 'a'),
        ]:
            with self.subTest(certs=certs, wanted=wanted):
                with self.assertRaises(RuntimeError):
                    verify_signer(certs, wanted)


if __name__ == '__main__':
    unittest.main()
