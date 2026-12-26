"""Negative tests of the release gate; no Android/Flutter runtime or APK."""
import unittest
import json
from pathlib import Path
from unittest.mock import patch
import xml.etree.ElementTree as ET

from prepare_local_qa import (ANDROID, APP_ID, LABEL, NATIVE_NAMESPACE, QA_RULE_NAME,
    BACKUP_DOMAINS, LOCAL_PERMISSION_ALLOWLIST, LOCAL_RECEIVERS, TOOLS, gradle, manifest,
    manifest_inventory, verify_manifest, verify_backup_rules, scan_bytes, credential_name)


def valid():
    return ET.fromstring(f'''<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="{APP_ID}">
      <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
      <application android:label="{LABEL}" android:allowBackup="false"
          android:fullBackupContent="false" android:debuggable="false"
          android:dataExtractionRules="@xml/{QA_RULE_NAME}">
        <activity android:name="{NATIVE_NAMESPACE}MainActivity" android:exported="true">
          <intent-filter><action android:name="android.intent.action.MAIN"/>
            <category android:name="android.intent.category.LAUNCHER"/></intent-filter>
        </activity>
        <receiver android:name="{NATIVE_NAMESPACE}RestAlarmReceiver" android:exported="false"/>
        <provider android:name="androidx.startup.InitializationProvider"
            android:authorities="{APP_ID}.androidx-startup" android:exported="false"/>
      </application>
    </manifest>''')


RES = f'''Package name={APP_ID} id=0x7f
  type xml id=0x12 entryCount=1
    resource 0x7f120001 xml/{QA_RULE_NAME}
      () (file) res/xml/{QA_RULE_NAME}.xml type=XML
'''


def check(root, dump=RES):
    return verify_manifest(ET.tostring(root, encoding='unicode'), dump)


class SigningOverlay(unittest.TestCase):
    def test_release_signer_has_no_debug_or_official_fallback(self):
        source = """plugins {\n    id("com.android.application")\n}\n\nval releaseKeystorePath = System.getenv("ANDROID_KEYSTORE_PATH")
val hasReleaseSigning = !releaseKeystorePath.isNullOrBlank()

android {
    defaultConfig {
        applicationId = "com.clara.miautreino"
        val pushConfig = mapOf(
            "google_app_id" to "GYMIAU_FCM_APP_ID",
        )
        // You can update the following values
        versionName = flutter.versionName
    }
    if (hasReleaseSigning) {
        signingConfigs.create("release") {
            storeFile = file(releaseKeystorePath!!)
            storePassword = System.getenv("ANDROID_KEYSTORE_PASSWORD")
            keyAlias = System.getenv("ANDROID_KEY_ALIAS")
            keyPassword = System.getenv("ANDROID_KEY_PASSWORD")
        }
    }
    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(
                if (hasReleaseSigning) "release" else "debug",
            )
        }
    }
}
"""
        result = gradle(source)
        self.assertIn('applicationId = "'+APP_ID+'"', result)
        self.assertIn('System.getenv("RUNNER_TEMP")', result)
        self.assertIn('treino-local-qa-signing/local-qa.jks', result)
        self.assertIn('qaRunnerRoot.canonicalFile == qaRunnerRoot.absoluteFile', result)
        self.assertIn('qaSigningKey.isFile && qaSigningKey.canonicalFile == qaSigningKey.absoluteFile', result)
        self.assertIn('storeFile = qaSigningKey', result)
        self.assertIn('storeType = "JKS"', result)
        self.assertIn('keyAlias = "localqa"', result)
        self.assertEqual(result.count('signingConfig ='), 1)
        self.assertIn('signingConfig = signingConfigs.getByName("qaLocal")', result)
        for forbidden in ('ANDROID_KEYSTORE', 'ANDROID_KEY_ALIAS', 'ANDROID_KEY_PASSWORD',
                          'GYMIAU_FCM_', 'hasReleaseSigning', 'getByName("debug")'):
            self.assertNotIn(forbidden, result)


class ManifestGate(unittest.TestCase):
    def test_valid(self):
        self.assertEqual(check(valid()), 'res/xml/'+QA_RULE_NAME+'.xml')

    def test_release_debuggable_gate(self):
        m = valid()
        m.find('application').attrib.pop(ANDROID+'debuggable')
        self.assertEqual(check(m), 'res/xml/'+QA_RULE_NAME+'.xml')
        m.find('application').set(ANDROID+'debuggable', 'true')
        with self.assertRaises(RuntimeError):
            check(m)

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

    def test_inventory_sanitized_bounded_and_gate_unchanged(self):
        m = valid()
        app = m.find('application')
        ET.SubElement(m, 'permission', {ANDROID+'name': APP_ID+'.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION',
                                       ANDROID+'protectionLevel': '0x00000002'})
        ET.SubElement(app, 'meta-data', {ANDROID+'name': 'synthetic.metadata',
                                         ANDROID+'value': 'fixture secret never logged'})
        ET.SubElement(app, 'service', {ANDROID+'name': 'sensitive raw service value',
                                       ANDROID+'exported': 'sensitive raw exported value'})
        app.find('provider').set(ANDROID+'authorities', 'sensitive raw authority value')
        for i in range(70):
            ET.SubElement(m, 'uses-permission', {ANDROID+'name': f'com.example.permission.QA_{i}'})
        ET.SubElement(m, 'permission', {ANDROID+'name': 'sensitive raw permission value',
                                       ANDROID+'protectionLevel': 'sensitive raw protection value'})
        inventory = manifest_inventory(ET.tostring(m, encoding='unicode'))
        encoded = json.dumps(inventory)
        self.assertNotIn('fixture secret', encoded)
        self.assertNotIn('synthetic.metadata', encoded)
        self.assertNotIn('sensitive raw', encoded)
        self.assertIn('0x00000002', encoded)
        self.assertIn('com.example.permission.QA_0', encoded)
        self.assertIn('<invalid>', encoded)
        self.assertEqual(inventory['requested_permissions']['count'], 71)
        self.assertEqual(len(inventory['requested_permissions']['entries']), 64)
        self.assertEqual(inventory['applications']['entries'][0]['components']['count'], 4)
        with self.assertRaises(RuntimeError):
            check(m)
        good = valid()
        ET.SubElement(good, 'permission', {ANDROID+'name': APP_ID+'.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION',
                                          ANDROID+'protectionLevel': 'signature'})
        self.assertEqual(check(good), 'res/xml/'+QA_RULE_NAME+'.xml')
        good.find('permission').set(ANDROID+'protectionLevel', '0x00000002')
        self.assertEqual(check(good), 'res/xml/'+QA_RULE_NAME+'.xml')
        good.find('permission').set(ANDROID+'protectionLevel', '0x00000012')
        with self.assertRaisesRegex(RuntimeError, 'unreviewed permission declaration'):
            check(good)

    def test_observed_inventory_exact_removals_and_signature_bits(self):
        observed = (
            ('service', 'androidx.health.platform.client.impl.sdkservice.HealthDataSdkService'),
            ('provider', 'io.flutter.plugins.imagepicker.ImagePickerFileProvider'),
            ('service', 'com.google.android.gms.metadata.ModuleDependencies'),
            ('service', 'com.baseflow.geolocator.GeolocatorLocationService'),
            ('receiver', 'dev.fluttercommunity.plus.share.SharePlusPendingIntent'),
            ('service', 'com.google.android.datatransport.runtime.backends.TransportBackendDiscovery'),
            ('service', 'com.google.android.datatransport.runtime.scheduling.jobscheduling.JobInfoSchedulerService'),
            ('receiver', 'com.google.android.datatransport.runtime.scheduling.jobscheduling.AlarmManagerSchedulerBroadcastReceiver'),
        )
        source = valid()
        tree = ET.ElementTree(source)
        with patch.object(ET, 'parse', return_value=tree), \
             patch.object(ET.ElementTree, 'write'), \
             patch.object(Path, 'exists', return_value=False), \
             patch.object(Path, 'mkdir'):
            manifest(Path('/fixture'))
        for tag, name in observed:
            matching = [node for node in source.find('application').findall(tag)
                        if node.get(ANDROID+'name') == name]
            self.assertEqual(len(matching), 1)
            self.assertEqual(matching[0].attrib, {
                ANDROID+'name': name, TOOLS+'node': 'remove'})
        # Model the observed six safe permission names and four retained components.
        merged = valid()
        for node in merged.findall('uses-permission'):
            merged.remove(node)
        for name in sorted(LOCAL_PERMISSION_ALLOWLIST):
            ET.SubElement(merged, 'uses-permission', {ANDROID+'name': name})
        reminder = NATIVE_NAMESPACE+'WorkoutReminderReceiver'
        receiver = ET.SubElement(merged.find('application'), 'receiver',
                                 {ANDROID+'name': reminder, ANDROID+'exported': 'false'})
        intent = ET.SubElement(receiver, 'intent-filter')
        for action in sorted(LOCAL_RECEIVERS[reminder]):
            ET.SubElement(intent, 'action', {ANDROID+'name': action})
        declaration = ET.SubElement(merged, 'permission', {
            ANDROID+'name': APP_ID+'.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION'})
        for level in ('signature', '0x2', '0x02', '0x00000002'):
            with self.subTest(level=level):
                declaration.set(ANDROID+'protectionLevel', level)
                self.assertEqual(check(merged), 'res/xml/'+QA_RULE_NAME+'.xml')
        for level in ('0x0', '0x1', '0x3', '0x12', '0x00000012', '0x80000002',
                      '0x000000002', '0x2 ', '2', 'signature|privileged',
                      'signatureOrSystem', 'normal', ''):
            with self.subTest(level=level):
                declaration.set(ANDROID+'protectionLevel', level)
                with self.assertRaisesRegex(RuntimeError, 'unreviewed permission declaration'):
                    check(merged)
        declaration.set(ANDROID+'protectionLevel', '0x2')
        for tag, name in observed:
            for exported in ('true', 'false'):
                node = ET.SubElement(merged.find('application'), tag,
                                     {ANDROID+'name': name, ANDROID+'exported': exported})
                with self.subTest(name=name, exported=exported):
                    with self.assertRaisesRegex(RuntimeError, 'unreviewed merged component'):
                        check(merged)
                merged.find('application').remove(node)
        extra = ET.SubElement(merged, 'permission', {ANDROID+'name': 'com.example.extra',
                                                    ANDROID+'protectionLevel': '0x2'})
        with self.assertRaisesRegex(RuntimeError, 'unreviewed permission declaration'):
            check(merged)
        merged.remove(extra)
        self.assertEqual(check(merged), 'res/xml/'+QA_RULE_NAME+'.xml')

    def test_fcm_receive_removed_but_merged_permission_still_denied(self):
        name = 'com.google.android.c2dm.permission.RECEIVE'
        source = valid()
        ET.SubElement(source, 'uses-permission', {ANDROID+'name': name})
        tree = ET.ElementTree(source)
        # Run the real overlay against a synthetic tree without filesystem writes.
        with patch.object(ET, 'parse', return_value=tree), \
             patch.object(ET.ElementTree, 'write'), \
             patch.object(Path, 'exists', return_value=False), \
             patch.object(Path, 'mkdir'):
            manifest(Path('/fixture'))
        matching = [n for n in source.findall('uses-permission')
                    if n.get(ANDROID+'name') == name]
        self.assertEqual(len(matching), 1)
        self.assertEqual(matching[0].attrib, {ANDROID+'name': name, TOOLS+'node': 'remove'})
        merged = valid()
        ET.SubElement(merged, 'uses-permission', {ANDROID+'name': name})
        with self.assertRaisesRegex(RuntimeError, 'unreviewed requested permission'):
            check(merged)

    def test_unknown_permission_diagnostics_names_only(self):
        m = valid()
        ET.SubElement(m, 'uses-permission', {ANDROID+'name': 'com.example.permission.QA_UNKNOWN'})
        ET.SubElement(m, 'uses-permission', {ANDROID+'name': 'fixture secret with whitespace'})
        ET.SubElement(m, 'uses-permission')
        with self.assertRaises(RuntimeError) as err:
            check(m)
        self.assertIn('com.example.permission.QA_UNKNOWN', str(err.exception))
        self.assertIn('omitted=2', str(err.exception))
        self.assertNotIn('fixture secret', str(err.exception))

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


class BackupAndMarkerGate(unittest.TestCase):
    def test_backup_reference_exact_identity_and_sdk_numeric_encoding(self):
        root = valid()
        expected = 'res/xml/'+QA_RULE_NAME+'.xml'
        app = root.find('application')
        for ref in ('@xml/'+QA_RULE_NAME, '@'+APP_ID+':xml/'+QA_RULE_NAME,
                    '@0x7f120001', '@ref/0x7f120001', '@ref/0X7F120001'):
            with self.subTest(ref=ref):
                app.set(ANDROID+'dataExtractionRules', ref)
                self.assertEqual(check(root), expected)
        # Rendered IDs can omit leading zeros; only integer equality is accepted.
        app.set(ANDROID+'dataExtractionRules', '@ref/0x7120001')
        self.assertEqual(check(root, RES.replace('0x7f120001', '0X07120001')), expected)
        for ref in ('@ref/0x7f120002', '@0x7f120002', '@attr/0x7f120001',
                    '?0x7f120001', '@ref/0x07f120001', '@ref/0x7f120001 ',
                    '@other.package:xml/'+QA_RULE_NAME, '@xml/other',
                    'fixture secret not a reference'):
            with self.subTest(ref=ref):
                app.set(ANDROID+'dataExtractionRules', ref)
                with self.assertRaisesRegex(RuntimeError, 'do not name exact QA resource') as err:
                    check(root)
                self.assertNotIn('fixture secret', str(err.exception))
        app.set(ANDROID+'dataExtractionRules', '@ref/0x7f120001')
        for dump in (
            RES.replace('type=XML', 'type=XML\n      (v31) (file) res/xml/other.xml type=XML'),
            RES.replace('() (file)', '(v31) (file)'),
            RES.replace('() (file) res/xml/'+QA_RULE_NAME+'.xml type=XML', '() @0x7f120002'),
            RES.replace(APP_ID, 'other.package'),
            RES.replace('0x7f120001', '0x17f120001'),
            RES + RES,
        ):
            with self.assertRaises(RuntimeError):
                check(root, dump)

    def test_rule_config_alternatives_and_aliases_denied(self):
        root = valid()
        for dump in (
            RES.replace('type=XML', 'type=XML\n      (v31) (file) res/xml/other.xml type=XML'),
            RES.replace('() (file)', '(v31) (file)'),
            RES.replace('() (file) res/xml/'+QA_RULE_NAME+'.xml type=XML', '() @0x7f120002'),
            RES.replace(APP_ID, 'other.package'),
            RES.replace('res/xml/', 'res/../'),
        ):
            with self.assertRaises(RuntimeError):
                check(root, dump)
        m = valid()
        m.find('application').set(ANDROID+'dataExtractionRules', '@xml/other')
        with self.assertRaises(RuntimeError):
            check(m)

    def test_all_domains_both_modes(self):
        root = ET.Element('data-extraction-rules')
        for kind in ('cloud-backup', 'device-transfer'):
            attrs = {'disableIfNoEncryptionCapabilities': 'true'} if kind == 'cloud-backup' else {}
            group = ET.SubElement(root, kind, attrs)
            for domain in sorted(BACKUP_DOMAINS):
                ET.SubElement(group, 'exclude', {'domain': domain, 'path': '.'})
        verify_backup_rules(ET.tostring(root))
        for mutation in ('remove_transfer', 'remove_domain', 'include', 'bad_path'):
            m = ET.fromstring(ET.tostring(root))
            if mutation == 'remove_transfer':
                m.remove(m.find('device-transfer'))
            elif mutation == 'remove_domain':
                m.find('device-transfer').remove(m.find('device-transfer/exclude'))
            elif mutation == 'include':
                m.find('cloud-backup/exclude').tag = 'include'
            else:
                m.find('device-transfer/exclude').set('path', 'one-file')
            with self.assertRaises(RuntimeError):
                verify_backup_rules(ET.tostring(m))

    def test_marker_scan_without_values(self):
        scan_bytes(b'https://offline.invalid and synthetic content', 'fixture')
        for value in (b'gpdlrimrskohvgcanuod', 'miau-conta.vercel.app'.encode('utf-16-le'),
                      b'sb_secret_FAKE_FIXTURE', b'BEGIN PRIVATE KEY'):
            with self.assertRaises(RuntimeError):
                scan_bytes(value, 'fixture')
        for name in ('assets/.env.prod', 'assets/google-services.json', 'assets/key.p12'):
            self.assertTrue(credential_name(name))
        self.assertFalse(credential_name('assets/fonts/license.txt'))

    def test_credential_shapes_report_no_values(self):
        # Construct deliberately fake shapes; never store a real credential.
        examples = [
            b'eyJ' + b'A'*7 + b'.' + b'B'*16 + b'.' + b'C'*23,
            b'AKIA' + b'Z'*16,
            b'AIza' + b'Q'*35,
            b'ghp_' + b'K'*36,
            b'github_pat_' + b'T'*48,
        ]
        for fake in examples:
            with self.assertRaises(RuntimeError) as error:
                scan_bytes(fake, 'fixture')
            self.assertIn('fixture', str(error.exception))
            self.assertNotIn(fake.decode('ascii'), str(error.exception))
        scan_bytes(b'AKIA_short and ghp_example', 'fixture')



if __name__ == '__main__':
    unittest.main()
