#!/usr/bin/env python3
"""Prepare a throwaway Android-only QA source from the exact reviewed #181.

No network, credentials, builds, deployment or edits to the source checkout.
Run only in an isolated directory; the original app must remain installed.
"""
import argparse
import hashlib
import io
import json
import re
import subprocess
import tarfile
import zipfile
import xml.etree.ElementTree as ET
from pathlib import Path

BASE = '858ae034815455c6a58ef4a5f7545f15302c9e0f'
APP_ID = 'com.clara.miautreino.localqa'
LABEL = 'Miau Treino QA LOCAL'
ANDROID = '{http://schemas.android.com/apk/res/android}'
TOOLS = '{http://schemas.android.com/tools}'
BLOCKED_PERMISSIONS = (
    'INTERNET', 'ACCESS_NETWORK_STATE', 'ACCESS_WIFI_STATE',
    'ACCESS_COARSE_LOCATION', 'ACCESS_FINE_LOCATION',
    'REQUEST_INSTALL_PACKAGES', 'health.READ_EXERCISE',
    'health.READ_HEALTH_DATA_IN_BACKGROUND',
)
LOCAL_PERMISSION_ALLOWLIST = {
    'android.permission.POST_NOTIFICATIONS', 'android.permission.SCHEDULE_EXACT_ALARM',
    'android.permission.VIBRATE', 'android.permission.RECEIVE_BOOT_COMPLETED',
    'android.permission.WAKE_LOCK', APP_ID + '.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION',
}
NATIVE_NAMESPACE = 'com.clara.miautreino.'
LOCAL_RECEIVERS = {
    NATIVE_NAMESPACE + 'WorkoutReminderReceiver': {
        'android.intent.action.BOOT_COMPLETED', 'android.intent.action.MY_PACKAGE_REPLACED',
        'android.intent.action.TIME_SET', 'android.intent.action.TIMEZONE_CHANGED',
        'android.app.action.SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED',
    },
    NATIVE_NAMESPACE + 'RestAlarmReceiver': set(),
}
QA_RULE_NAME = 'treino_qa_no_transfer'
BACKUP_DOMAINS = {
    'root', 'file', 'database', 'sharedpref', 'external',
    'device_root', 'device_file', 'device_database', 'device_sharedpref',
}
# Fixed public identifiers and credential *types*, never real credential values.
RUNTIME_MARKERS = {
    'production database project': b'gpdlrimrskohvgcanuod',
    'production account callback': b'miau-conta.vercel.app',
    'production web origin': b'miau-treino.vercel.app',
    'official update endpoint': b'api.github.com/repos/claralimasilva/miau-treino/releases',
    'official release endpoint': b'github.com/claralimasilva/miau-treino/releases',
    'official version feed': b'claralimasilva.github.io/miau-treino/version.json',
    'Supabase publishable key marker': b'sb_publishable_',
    'Supabase secret marker': b'sb_secret_',
    'private key marker': b'BEGIN PRIVATE KEY',
    'RSA private key marker': b'BEGIN RSA PRIVATE KEY',
}
# Bounded shapes only; no credential values are taken from any account.
# These may yield false positives; an unreviewed match always stops QA.
CREDENTIAL_SHAPES = {
    'JWT-like credential': re.compile(rb'(?<![A-Za-z0-9_-])eyJ[A-Za-z0-9_-]{5,2048}\.[A-Za-z0-9_-]{8,4096}\.[A-Za-z0-9_-]{16,2048}(?![A-Za-z0-9_-])'),
    'AWS access-key-like identifier': re.compile(rb'(?<![A-Z0-9])(?:AKIA|ASIA)[A-Z0-9]{16}(?![A-Z0-9])'),
    'Google key-like credential': re.compile(rb'(?<![A-Za-z0-9_-])AIza[A-Za-z0-9_-]{35}(?![A-Za-z0-9_-])'),
    'GitHub token-like credential': re.compile(rb'(?<![A-Za-z0-9_])(?:gh[pousr]_[A-Za-z0-9]{30,255}|github_pat_[A-Za-z0-9_]{30,255})(?![A-Za-z0-9_])'),
}
REMOVED_COMPONENTS = {
    '.GymiauPushService', '.MiauMediaAccessService', '.FitnessPermissionActivity',
    '.FitnessRationaleActivity', '.ViewFitnessPermissionUsageActivity',
}


def once(text, old, new):
    if text.count(old) != 1:
        raise RuntimeError('Pinned source did not match an expected QA edit')
    return text.replace(old, new, 1)


def replace_between(text, start, end, new):
    if text.count(start) != 1:
        raise RuntimeError('QA edit start not unique')
    a = text.index(start)
    b = text.index(end, a + len(start))
    return text[:a] + new + text[b:]


def edit(root, path, fn):
    p = root / path
    p.write_text(fn(p.read_text()), encoding='utf-8')


def gradle(text):
    text = once(text, 'plugins {', 'import java.io.File\n\nplugins {')
    text = once(text, 'applicationId = "com.clara.miautreino"',
                'applicationId = "' + APP_ID + '"')
    text = replace_between(text,
        'val releaseKeystorePath = System.getenv("ANDROID_KEYSTORE_PATH")',
        'android {', """// QA-only runner key. Never use the default debug or official release signer.
val qaRunnerRoot = File(requireNotNull(System.getenv("RUNNER_TEMP")) {
    "Disposable QA runner path required"
})
require(qaRunnerRoot.isAbsolute && qaRunnerRoot.isDirectory &&
    qaRunnerRoot.canonicalFile == qaRunnerRoot.absoluteFile) { "Invalid QA runner path" }
val qaSigningKey = File(qaRunnerRoot, "treino-local-qa-signing/local-qa.jks")
require(qaSigningKey.isFile && qaSigningKey.canonicalFile == qaSigningKey.absoluteFile) {
    "Disposable QA key missing or noncanonical"
}

""")
    text = replace_between(text, '    if (hasReleaseSigning) {',
        '    buildTypes {', """    signingConfigs.create("qaLocal") {
        storeFile = qaSigningKey
        storeType = "JKS"
        storePassword = "android"
        keyAlias = "localqa"
        keyPassword = "android"
    }

""")
    text = once(text, """            signingConfig = signingConfigs.getByName(
                if (hasReleaseSigning) "release" else "debug",
            )""", '            signingConfig = signingConfigs.getByName("qaLocal")')
    # Do not import Firebase project configuration from a build environment.
    text = replace_between(text, '        val pushConfig = mapOf(',
                           '        // You can update the following values', '')
    return once(text, 'versionName = flutter.versionName',
                'versionName = "0.0.0-localqa"')


def manifest(root):
    ET.register_namespace('android', ANDROID[1:-1])
    ET.register_namespace('tools', TOOLS[1:-1])
    path = root / 'android/app/src/main/AndroidManifest.xml'
    tree = ET.parse(path)
    m = tree.getroot()
    names = {'android.permission.' + x for x in BLOCKED_PERMISSIONS}
    # FCM's dependency manifest adds this permission even without push services.
    names.add('com.google.android.c2dm.permission.RECEIVE')
    for tag in list(m):
        if tag.tag.startswith('uses-permission') and tag.get(ANDROID+'name') in names:
            m.remove(tag)
    for name in sorted(names):
        # Also remove permissions contributed by merged Android libraries.
        ET.SubElement(m, 'uses-permission',
                      {ANDROID+'name': name, TOOLS+'node': 'remove'})
    app = m.find('application')
    if app is None:
        raise RuntimeError('QA application missing')
    app.set(ANDROID+'label', LABEL)
    app.set(ANDROID+'allowBackup', 'false')
    app.set(ANDROID+'fullBackupContent', 'false')
    app.set(ANDROID+'dataExtractionRules', '@xml/' + QA_RULE_NAME)
    rules = root / ('android/app/src/main/res/xml/' + QA_RULE_NAME + '.xml')
    if rules.exists():
        raise RuntimeError('QA backup resource unexpectedly exists')
    rules.parent.mkdir(parents=True, exist_ok=True)
    extraction = ET.Element('data-extraction-rules')
    for kind in ('cloud-backup', 'device-transfer'):
        attrs = {'disableIfNoEncryptionCapabilities': 'true'} if kind == 'cloud-backup' else {}
        group = ET.SubElement(extraction, kind, attrs)
        for domain in sorted(BACKUP_DOMAINS):
            ET.SubElement(group, 'exclude', {'domain': domain, 'path': '.'})
    ET.indent(extraction)
    ET.ElementTree(extraction).write(rules, encoding='utf-8', xml_declaration=True)
    # AGP sets debuggability for the release build; the final APK gate checks it.
    app.attrib.pop(ANDROID+'debuggable', None)
    for queries in list(m.findall('queries')):
        m.remove(queries)
    for tag in list(app):
        if tag.get(ANDROID+'name') in REMOVED_COMPONENTS:
            app.remove(tag)
        elif tag.tag == 'activity' and tag.get(ANDROID+'name') == '.MainActivity':
            for intent in list(tag.findall('intent-filter')):
                if not any(a.get(ANDROID+'name') == 'android.intent.action.MAIN'
                           for a in intent.findall('action')):
                    tag.remove(intent)
    # Known library entrypoints not needed by local history. The final
    # allowlist below refuses every other unreviewed merged component.
    for tag, name in (
        ('receiver', 'androidx.profileinstaller.ProfileInstallReceiver'),
        ('receiver', 'com.google.firebase.iid.FirebaseInstanceIdReceiver'),
        ('provider', 'com.google.firebase.provider.FirebaseInitProvider'),
        ('service', 'com.google.firebase.components.ComponentDiscoveryService'),
        ('service', 'com.google.firebase.messaging.FirebaseMessagingService'),
        ('activity', 'com.google.android.gms.common.api.GoogleApiActivity'),
        ('provider', 'dev.fluttercommunity.plus.share.ShareFileProvider'),
        # Exact additional library components observed in the disposable APK.
        ('service', 'androidx.health.platform.client.impl.sdkservice.HealthDataSdkService'),
        ('provider', 'io.flutter.plugins.imagepicker.ImagePickerFileProvider'),
        ('service', 'com.google.android.gms.metadata.ModuleDependencies'),
        ('service', 'com.baseflow.geolocator.GeolocatorLocationService'),
        ('receiver', 'dev.fluttercommunity.plus.share.SharePlusPendingIntent'),
        ('service', 'com.google.android.datatransport.runtime.backends.TransportBackendDiscovery'),
        ('service', 'com.google.android.datatransport.runtime.scheduling.jobscheduling.JobInfoSchedulerService'),
        ('receiver', 'com.google.android.datatransport.runtime.scheduling.jobscheduling.AlarmManagerSchedulerBroadcastReceiver'),
    ):
        ET.SubElement(app, tag, {ANDROID+'name': name, TOOLS+'node': 'remove'})
    ET.indent(tree, space='    ')
    tree.write(path, encoding='utf-8', xml_declaration=True)


def main_dart(text):
    text = once(text, '  await initializeTrainingOAuth();', '')
    text = once(text, '    unawaited(_weather.initialize());', '')
    text = once(text, '    title: \'Miau Treino\',',
                '    title: \'Miau Treino QA LOCAL\',')
    text = replace_between(text,
        'WorkoutMediaController? _newWorkoutMediaController() =>',
        'const _appInfoChannel', 'WorkoutMediaController? _newWorkoutMediaController() => null;\n\n')
    text = replace_between(text, '  Future<void> _checkUpdatesWhenIdle() async {',
        '  void _syncCloud() {', '  Future<void> _checkUpdatesWhenIdle() async {}\n\n')
    text = replace_between(text, '  void _syncCloud() {',
        '  bool get _canCheckGymiauNotices =>', '  void _syncCloud() {}\n\n')
    text = replace_between(text, '  bool get _canCheckGymiauNotices =>',
        '  void _onGymiauAppState(', '  bool get _canCheckGymiauNotices => false;\n\n')
    text = replace_between(text, '  Future<void> _openGymiauNoticeFromSystem() async {',
        '  Future<void> _readNativeGymiauInvite() async {',
        '  Future<void> _openGymiauNoticeFromSystem() async {}\n\n')
    text = replace_between(text, '  Future<void> _readNativeGymiauInvite() async {',
        '  @override\n  void dispose()', '  Future<void> _readNativeGymiauInvite() async {}\n\n')
    text = once(text, '      if (!widget.store.cloudApplying) setState(() => _tab = value);',
                '      if (value != 2 && !widget.store.cloudApplying) setState(() => _tab = value);')
    # Keep local workouts, history and reports; hide external device integrations.
    text = once(text, "              if (_showsAndroidSettings) ...[\n                ListTile(\n                  contentPadding: settingsHeaderPadding,\n                  leading: const MiauIcon(Icons.favorite_border_rounded),",
                "              if (false) ...[\n                ListTile(\n                  contentPadding: settingsHeaderPadding,\n                  leading: const MiauIcon(Icons.favorite_border_rounded),")
    text = replace_between(text,
        '                  if (kIsWeb) ...[\n                    const PwaInstallNotice(inSettings: true),',
        '                  const _AppAboutCard(),',
        "                  const ListTile(title: Text('Atualizações desativadas nesta cópia de teste')),\n")
    # A visibly distinct app and source without real account access.
    return once(text, """        title: Image.asset(
          'assets/images/miau-treino-logo.webp',
          height: 42,
          fit: BoxFit.contain,
          semanticLabel: 'Miau Treino',
        ),""", "        title: const Text('Miau Treino • QA LOCAL'),")


def cloud_client(text):
    text, count = re.subn(r"const cloudUrl = '[^']+';",
                         "const cloudUrl = 'https://offline.invalid';", text)
    if count != 1:
        raise RuntimeError('QA cloud URL not unique')
    text, count = re.subn(r"const cloudKey = '[^']+';", "const cloudKey = '';", text)
    if count != 1:
        raise RuntimeError('QA cloud key not unique')
    return text



def native_main(text):
    # Keep local screen-awake, alarm, reminder and workout-status methods.
    # Drop production entry handlers, OAuth/push/update/document/fitness/media
    # channels and the implementations they could call.
    text = replace_between(text, '    private val backupPicker =', 
        '    private var screenAwakeChannel:', '')
    text = replace_between(text, '    @Deprecated("Used by the Android document picker")',
        '    private var workoutChannel:', '')
    text = replace_between(text, '    private val executor =',
        '    override fun cleanUpFlutterEngine(', """
    private var permissionResult: MethodChannel.Result? = null

    // The exported launcher may still receive explicit arbitrary Intent data.
    // Pass only a clean MAIN intent to Flutter and never consume the original.
    private fun qaLauncherIntent() =
        Intent(this, MainActivity::class.java).setAction(Intent.ACTION_MAIN)

    override fun onNewIntent(intent: Intent) {
        val clean = qaLauncherIntent()
        setIntent(clean)
        super.onNewIntent(clean)
    }

""")
    text = replace_between(text, '        mediaBridge?.dispose()',
        '        workoutChannel?.setMethodCallHandler(null)', '')
    text = replace_between(text, '        GymiauNoticeDelivery.refreshChannelName(this)',
        '        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "miau_treino/app_info")', """
        // Explicitly deny account/social method calls even if a Dart route is
        // accidentally reached. No native OAuth opener or intent consumption.
        for (name in listOf(
            "com.clara.miautreino/oauth",
            "com.clara.miautreino/gymiau_invites",
            "com.clara.miautreino/gymiau_notifications",
        )) {
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, name)
                .setMethodCallHandler { _, result -> result.error("qa_local_only", null, null) }
        }
""")
    text = replace_between(text, '                    "checkForUpdate" -> checkForUpdate(result)',
        '                    else -> result.notImplemented()', """
                    "checkForUpdate", "openReleasePage", "startUpdateDownload",
                    "updateDownloadStatus", "installUpdate" ->
                        result.error("qa_local_only", null, null)
""")
    text = replace_between(text, '    private fun checkForUpdate(result: MethodChannel.Result)',
        '    override fun onCreate(savedInstanceState: Bundle?)', """
    private fun clearLocalAppData() {
        RestAlarm.clear(this)
        WorkoutReminder.reset(this)
    }

""")
    text = once(text, '        WorkoutNotificationVisibility.started()\n        super.onCreate(savedInstanceState)',
                '        setIntent(qaLauncherIntent())\n        WorkoutNotificationVisibility.started()\n        super.onCreate(savedInstanceState)')
    for line in ('        FitnessWork.setForeground(true)\n',
                 '        FitnessWork.setForeground(false)\n',
                 '        mediaBridge?.refresh()\n'):
        text = once(text, line, '')
    text = replace_between(text, '    override fun onDestroy() {',
        '    companion object {', '    override fun onDestroy() { super.onDestroy() }\n\n')
    for line in ('import android.app.DownloadManager\n', 'import android.os.Environment\n',
                 'import android.os.Handler\n', 'import android.os.Looper\n',
                 'import java.net.HttpURLConnection\n', 'import java.net.URL\n',
                 'import java.util.concurrent.Executors\n',
                 '        private const val REQUEST_INSTALL_PERMISSION = 8402\n'):
        text = once(text, line, '')
    # The build must fail at preparation if the pinned source still exposes
    # any of these removed implementation or callback paths.
    for banned in ('acceptOAuthCallback', 'acceptGymiauInvite', 'acceptGymiauNotice',
                   'Intent.ACTION_VIEW', 'backupPicker', 'GymiauPushDevice',
                   'FitnessWork.', 'FitnessBridge(', 'MiauMediaBridge(',
                   'enqueueUpdateDownload', 'installDownloadedApk',
                   'AndroidUpdateManifestSource(', 'pendingOAuthCallback'):
        if banned in text:
            raise RuntimeError('QA native external path retained: ' + banned)
    return text


def reports_dart(text):
    text = replace_between(text, '          actions: [\n            PopupMenuButton<_ReportFile>(',
        '        body: ListView(', '        ),\n')
    text = replace_between(text, '  Future<void> _export(',
        'class _PlanWorkout extends StatelessWidget {', '}\n\n')
    return text


def sharing_dart(text):
    return replace_between(text, 'Future<void> showWorkoutShareDialog(',
        'class _WorkoutShareDialog extends StatefulWidget {', """Future<void> showWorkoutShareDialog(
  BuildContext context,
  WorkoutRecord record,
  GenderPreference gender, {
  bool justFinished = false,
}) async {}

""")


def archived_overlay(source, target):
    source, target = source.resolve(), target.resolve()
    if target.exists() or target == source or source in target.parents:
        raise RuntimeError('Target must be a new directory outside source checkout')
    sha = subprocess.check_output(['git', '-C', str(source), 'rev-parse', 'HEAD'],
                                  text=True).strip()
    if sha != BASE:
        raise RuntimeError('Source must be the exact reviewed #181 commit')
    archive = subprocess.check_output(['git', '-C', str(source), 'archive', BASE])
    target.mkdir(parents=True, exist_ok=False)
    with tarfile.open(fileobj=io.BytesIO(archive)) as t:
        t.extractall(target, filter='data')
    edit(target, 'android/app/build.gradle.kts', gradle)
    manifest(target)
    edit(target, 'android/app/src/main/kotlin/com/clara/miautreino/MainActivity.kt', native_main)
    # The reviewed QA native channel no longer uses this network implementation.
    # Removing it from the disposable compile avoids shipping stale endpoints.
    (target / 'android/app/src/main/kotlin/com/clara/miautreino/AndroidUpdateManifestSource.kt').unlink()
    edit(target, 'lib/reports_screen.dart', reports_dart)
    edit(target, 'lib/share_workout_card.dart', sharing_dart)
    edit(target, 'lib/main.dart', main_dart)
    edit(target, 'lib/cloud_client.dart', cloud_client)
    # These routes/text are dormant in local QA. Remove their exact known
    # public production identifiers from the disposable archive only.
    edit(target, 'lib/gymiau_invite.dart', lambda s: once(
        s, "static const _vercelHost = 'miau-treino.vercel.app';",
        "static const _vercelHost = 'offline.invalid';"))
    edit(target, 'lib/whats_new.dart', lambda s: once(
        s, 'Acesse miau-treino.vercel.app no navegador. O novo endereço recebe as atualizações publicadas na versão Web.',
        'Cópia QA local: navegação e atualizações indisponíveis.'))
    edit(target, 'lib/miau_oauth_config.dart', lambda s: once(
        once(once(s, 'https://miau-treino.vercel.app/', 'https://offline.invalid/'),
             'https://miau-conta.vercel.app/callback/miau-treino',
             'https://offline.invalid/callback'),
        "const trainingOAuthEnabled = bool.fromEnvironment('MIAU_OAUTH_ENABLED');",
        'const trainingOAuthEnabled = false;'))
    edit(target, 'lib/cloud_auto.dart', lambda s: once(
        s, 'final trainingCloudClient = MiauCloud(http.Client());',
        """class _LocalQaHttp extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async =>
      throw const CloudFailure('Rede desativada nesta cópia de teste.');
}
final trainingCloudClient = MiauCloud(_LocalQaHttp(), persistSession: false);"""))
    # No auth screen initialization, import or secure session restore.
    edit(target, 'lib/cloud_panel.dart', lambda s: once(
        s, 'State<CloudPanel> createState() => _CloudPanelState();',
        'State<CloudPanel> createState() => _LocalQaCloudState();') + """
class _LocalQaCloudState extends State<CloudPanel> {
  @override
  Widget build(BuildContext context) => const ListTile(
    title: Text('QA LOCAL • sem Conta Miau'),
    subtitle: Text('Apenas dados fictícios. Não sincroniza com a nuvem.'),
  );
}
""")
    # No import of arbitrary real JSON backups; cloud/restore not under test.
    edit(target, 'lib/data_backup.dart', lambda s: once(
        s, 'State<DataBackupCard> createState() => _DataBackupCardState();',
        'State<DataBackupCard> createState() => _LocalQaBackupState();') + """
class _LocalQaBackupState extends State<DataBackupCard> {
  @override
  Widget build(BuildContext context) => const ListTile(
    title: Text('Importação desativada na cópia de teste'),
    subtitle: Text('Nunca importe um backup real neste ensaio.'),
  );
}
""")
    verify_source(target)
    (target / 'QA_LOCAL_PREPARED').write_text(BASE + '\n' + APP_ID + '\n')
    print('PREPARED ONLY (not built):', target)



def scan_bytes(data, label):
    lowered = data.lower()
    for name, marker in RUNTIME_MARKERS.items():
        # Scan UTF-8/ASCII and Android resource UTF-16 strings. Never print
        # the match bytes or a credential; identify the marker type/member.
        if marker.lower() in lowered or marker.decode('ascii').encode('utf-16-le') in data:
            raise RuntimeError('Refuse: ' + label + ' contains ' + name)
    for name, pattern in CREDENTIAL_SHAPES.items():
        if pattern.search(data):
            raise RuntimeError('Refuse: ' + label + ' contains ' + name)


def credential_name(name):
    base = name.rsplit('/', 1)[-1].lower()
    return (base == '.env' or base.startswith('.env.')
            or base in {'google-services.json', 'service-account.json', 'credentials.json',
                        'application_default_credentials.json', 'id_rsa', 'id_ed25519'}
            or base.endswith(('.jks', '.keystore', '.p12', '.pfx', '.pem', '.key')))


def verify_source(root):
    for prefix in ('lib', 'android/app/src/main'):
        for p in (root / prefix).rglob('*'):
            if not p.is_file():
                continue
            label = str(p.relative_to(root))
            if credential_name(label):
                raise RuntimeError('Refuse: credential-shaped QA source file ' + label)
            if p.suffix in {'.dart', '.kt', '.java', '.xml', '.json', '.properties', '.kts'}:
                scan_bytes(p.read_bytes(), label)


def scan_apk(apk):
    with zipfile.ZipFile(apk) as archive:
        total = 0
        seen = set()
        for member in archive.infolist():
            name = member.filename
            if (name in seen or '\\' in name or name.startswith('/')
                    or '..' in name.split('/') or member.flag_bits & 1
                    or (member.external_attr >> 16) & 0o170000 == 0o120000):
                raise RuntimeError('Refuse: unsafe APK ZIP member')
            seen.add(name)
            if credential_name(name):
                raise RuntimeError('Refuse: credential-shaped APK file ' + name)
            total += member.file_size
            if total > 512 * 1024 * 1024 or member.file_size > 128 * 1024 * 1024:
                raise RuntimeError('Refuse: APK scan size bound')
            if not member.is_dir():
                scan_bytes(archive.read(member), name)


def resolve_backup_xml(reference, dump):
    # aapt2 resource dump: require one entry named xml/<QA_RULE_NAME> in
    # the QA package and exactly one default file, no config alternatives.
    expected_name = 'xml/' + QA_RULE_NAME
    package = None
    matches = []
    active = None
    for line in dump.splitlines():
        x = re.match(r'^\s*Package name=([^\s]+)', line)
        if x:
            package = x.group(1)
            active = None
            continue
        x = re.match(r'^\s*resource (0[xX][0-9a-fA-F]+) (\S+)', line)
        if x:
            active = None
            if package == APP_ID and x.group(2) == expected_name:
                active = (x.group(1).lower(), [])
                matches.append(active)
            continue
        if active is not None and line.lstrip().startswith('('):
            active[1].append(line.strip())
    if len(matches) != 1:
        raise RuntimeError('Refuse: backup rule not unique in QA resources')
    resource_id, configurations = matches[0]
    if not re.fullmatch(r'0x[0-9a-f]{1,8}', resource_id):
        raise RuntimeError('Refuse: backup resource ID exceeds 32 bits')
    # apkanalyzer's binary XML ResourceIdResolver.NO_RESOLUTION renders
    # unresolved references as @ref/0x%x (AOSP tools/base commit 6a81855).
    # https://android.googlesource.com/platform/tools/base/+/6a81855c2fa102ae4532ad9a645e40177770a26a%5E%21/
    # Accept only the identical bounded numeric ID or the exact QA name,
    # never an attribute reference, another resource, or a re-resolved alias.
    numeric = re.fullmatch(r'@(?:(ref)/)?(0[xX][0-9a-fA-F]{1,8})', reference or '')
    named_match = reference in ('@' + expected_name, '@' + APP_ID + ':' + expected_name)
    if numeric:
        kind = 'apkanalyzer_ref' if numeric.group(1) else 'numeric_ref'
        same_id = int(numeric.group(2), 16) == int(resource_id, 16)
    else:
        kind = 'canonical_name' if named_match else 'unknown'
        same_id = False
    if not (named_match or same_id):
        # No raw reference or resource value in the diagnostic.
        raise RuntimeError('Refuse: manifest data rules do not name exact QA resource'
                           + f'; reference_kind={kind}; exact_numeric_id={same_id}')
    if len(configurations) != 1:
        raise RuntimeError('Refuse: backup resource has nondefault alternatives')
    m = re.fullmatch(r'\(\) \(file\) (res/[A-Za-z0-9_./-]+\.xml) type=XML',
                     configurations[0])
    if not m or '..' in m.group(1).split('/'):
        raise RuntimeError('Refuse: backup resource is an alias or unsafe path')
    return m.group(1)


def verify_backup_rules(xml):
    root = ET.fromstring(xml)
    if root.tag != 'data-extraction-rules' or root.attrib:
        raise RuntimeError('Refuse: invalid data extraction rules')
    groups = list(root)
    if [g.tag for g in groups] != ['cloud-backup', 'device-transfer']:
        raise RuntimeError('Refuse: both backup modes must be excluded')
    for group in groups:
        attrs = {'disableIfNoEncryptionCapabilities': 'true'} if group.tag == 'cloud-backup' else {}
        if group.attrib != attrs or len(group) != len(BACKUP_DOMAINS):
            raise RuntimeError('Refuse: incomplete backup mode exclusions')
        domains = set()
        for item in group:
            if (item.tag != 'exclude' or len(item) or set(item.attrib) != {'domain', 'path'}
                    or item.get('path') != '.' or item.get('domain') in domains):
                raise RuntimeError('Refuse: non-exclusion or ambiguous backup rule')
            domains.add(item.get('domain'))
        if domains != BACKUP_DOMAINS:
            raise RuntimeError('Refuse: incomplete backup domains')



def manifest_inventory(xml):
    """Bounded identifiers and fixed policy flags only; never emit manifest XML."""
    m = ET.fromstring(xml)

    def identifier(value, *, authority=False):
        if value is None:
            return None
        if not isinstance(value, str) or len(value) > 160:
            return '<invalid>'
        pattern = (r'(?:[A-Za-z][A-Za-z0-9_-]*\.)+[A-Za-z][A-Za-z0-9_-]*'
                   if authority else
                   r'\.?[A-Za-z_][A-Za-z0-9_$]*(?:\.[A-Za-z_][A-Za-z0-9_$]*)+')
        return value if re.fullmatch(pattern, value) else '<invalid>'

    def flag(value):
        return value if value in (None, 'true', 'false') else '<invalid>'

    def protection(value):
        if value is None:
            return None
        if len(value) <= 10 and re.fullmatch(r'0x[0-9a-fA-F]{1,8}', value):
            return value
        allowed = {'normal', 'dangerous', 'signature', 'signatureOrSystem',
                   'privileged', 'development', 'appop', 'pre23', 'installer',
                   'verifier', 'preinstalled', 'setup', 'instant', 'runtime',
                   'oem', 'vendorPrivileged', 'textClassifier', 'wellbeing',
                   'documenter', 'configurator', 'incidentReportApprover',
                   'appPredictor', 'companion', 'retailDemo', 'recents',
                   'role', 'knownSigner', 'module'}
        if len(value) <= 160 and set(value.split('|')) <= allowed:
            return value
        return '<invalid>'

    def batch(nodes, limit, convert):
        return {'count': len(nodes), 'entries': [convert(n) for n in nodes[:limit]]}

    def intent_names(intents, tag):
        nodes = [n for i in intents for n in i.findall(tag)]
        return batch(nodes, 12, lambda n: identifier(n.get(ANDROID+'name')))

    def component(n):
        intents = n.findall('intent-filter')
        facts = {'type': n.tag, 'name': identifier(n.get(ANDROID+'name')),
                 'exported': flag(n.get(ANDROID+'exported')),
                 'intent_count': len(intents),
                 'action_names': intent_names(intents, 'action'),
                 'category_names': intent_names(intents, 'category'),
                 'has_intent_data': any(i.findall('data') for i in intents)}
        if n.tag == 'provider':
            facts.update(authorities=identifier(n.get(ANDROID+'authorities'), authority=True),
                         grant_uris=flag(n.get(ANDROID+'grantUriPermissions')),
                         has_grant_rules=bool(n.findall('grant-uri-permission')),
                         has_path_permissions=bool(n.findall('path-permission')))
        return facts

    def application(n):
        return {'name': identifier(n.get(ANDROID+'name')),
                'label_matches': n.get(ANDROID+'label') == LABEL,
                'allow_backup': flag(n.get(ANDROID+'allowBackup')),
                'backup_disabled': n.get(ANDROID+'fullBackupContent') == 'false',
                'has_extraction_rules': n.get(ANDROID+'dataExtractionRules') is not None,
                'debuggable': flag(n.get(ANDROID+'debuggable')),
                'components': batch([c for c in n if c.tag in
                    ('activity', 'activity-alias', 'receiver', 'service', 'provider')],
                    40, component)}

    return {'package': identifier(m.get('package')),
            'requested_permissions': batch(
                [n for n in m if n.tag.startswith('uses-permission')], 64,
                lambda n: identifier(n.get(ANDROID+'name'))),
            'declared_permissions': batch(m.findall('permission'), 64,
                lambda n: {'name': identifier(n.get(ANDROID+'name')),
                           'protection_level': protection(n.get(ANDROID+'protectionLevel'))}),
            'applications': batch(m.findall('application'), 2, application)}


def verify_manifest(xml, resource_dump):
    m = ET.fromstring(xml)
    if m.get('package') != APP_ID:
        raise RuntimeError('Refuse: APK package does not match isolated QA')
    apps = m.findall('application')
    if len(apps) != 1:
        raise RuntimeError('Refuse: unexpected application count')
    app = apps[0]
    if app.get(ANDROID+'label') != LABEL:
        raise RuntimeError('Refuse: APK label does not match isolated QA')
    if (app.get(ANDROID+'allowBackup') != 'false'
            or app.get(ANDROID+'fullBackupContent') != 'false'
            or app.get(ANDROID+'dataExtractionRules') is None
            or app.get(ANDROID+'debuggable') not in (None, 'false')):
        raise RuntimeError('Refuse: Android backup/restore/debug not blocked')
    if app.get(ANDROID+'name') not in (None, 'android.app.Application'):
        raise RuntimeError('Refuse: unreviewed Application class')
    permissions = {x.get(ANDROID+'name') for x in m
                   if x.tag.startswith('uses-permission')}
    unexpected = permissions - LOCAL_PERMISSION_ALLOWLIST
    if unexpected:
        # Names only: malformed values must never enter CI diagnostics.
        valid_names = sorted(name for name in unexpected
                             if isinstance(name, str) and len(name) <= 160
                             and re.fullmatch(r'(?:[A-Za-z][A-Za-z0-9_]*\.)+[A-Za-z][A-Za-z0-9_]*', name))
        omitted = len(unexpected) - min(len(valid_names), 20)
        raise RuntimeError('Refuse: unreviewed requested permission: '
                           + ', '.join(valid_names[:20]) + f'; omitted={omitted}')
    for declaration in m.findall('permission'):
        # PermissionInfo.PROTECTION_SIGNATURE is exactly 2 (0x00000002).
        # https://developer.android.com/reference/android/content/pm/PermissionInfo#PROTECTION_SIGNATURE
        level = declaration.get(ANDROID+'protectionLevel')
        signature_only = level == 'signature' or bool(re.fullmatch(r'0x0{0,7}2', level or ''))
        if (declaration.get(ANDROID+'name') != APP_ID+'.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION'
                or not signature_only):
            raise RuntimeError('Refuse: unreviewed permission declaration')
    launcher_count = 0
    seen = set()
    for node in list(app):
        if node.tag not in ('activity', 'activity-alias', 'receiver', 'service', 'provider'):
            continue
        name = node.get(ANDROID+'name')
        if name in seen:
            raise RuntimeError('Refuse: duplicate component')
        seen.add(name)
        intents = node.findall('intent-filter')
        if any(intent.findall('data') for intent in intents):
            raise RuntimeError('Refuse: external data/deep link intent filter')
        actions = {x.get(ANDROID+'name') for i in intents for x in i.findall('action')}
        categories = {x.get(ANDROID+'name') for i in intents for x in i.findall('category')}
        exported = node.get(ANDROID+'exported')
        if node.tag == 'activity' and name == NATIVE_NAMESPACE+'MainActivity':
            if (exported != 'true' or len(intents) != 1
                    or actions != {'android.intent.action.MAIN'}
                    or categories != {'android.intent.category.LAUNCHER'}):
                raise RuntimeError('Refuse: QA launcher has other entrypoints')
            launcher_count += 1
        elif node.tag == 'receiver' and name in LOCAL_RECEIVERS:
            if exported != 'false' or actions != LOCAL_RECEIVERS[name] or categories:
                raise RuntimeError('Refuse: QA receiver has unexpected exposure')
        elif node.tag == 'provider' and name == 'androidx.startup.InitializationProvider':
            if (exported != 'false' or intents
                    or node.get(ANDROID+'authorities') != APP_ID+'.androidx-startup'
                    or node.get(ANDROID+'grantUriPermissions') not in (None, 'false')
                    or node.findall('grant-uri-permission') or node.findall('path-permission')):
                raise RuntimeError('Refuse: startup provider exposed')
        else:
            raise RuntimeError('Refuse: unreviewed merged component')
    if launcher_count != 1:
        raise RuntimeError('Refuse: one QA launcher required')
    return resolve_backup_xml(app.get(ANDROID+'dataExtractionRules'), resource_dump)


def cli():
    p = argparse.ArgumentParser()
    sub = p.add_subparsers(dest='command', required=True)
    a = sub.add_parser('prepare')
    a.add_argument('source', type=Path)
    a.add_argument('target', type=Path)
    a = sub.add_parser('verify')
    a.add_argument('apk', type=Path)
    a.add_argument('--apkanalyzer', required=True)
    a.add_argument('--apksigner', required=True)
    a.add_argument('--aapt2', required=True)
    a.add_argument('--java', required=True)
    a.add_argument('--apksig-jar', required=True)
    a.add_argument('--expected-signer-sha256', required=True)
    args = p.parse_args()
    if args.command == 'prepare':
        archived_overlay(args.source, args.target)
    else:
        # Parse the manifest directly from these exact APK bytes, not a
        # caller-supplied XML that could refer to a different artifact.
        digest = hashlib.sha256(args.apk.read_bytes()).hexdigest()
        xml = subprocess.check_output([args.apkanalyzer, 'manifest', 'print',
                                       str(args.apk)], text=True)
        dump = subprocess.check_output([args.aapt2, 'dump', 'resources', str(args.apk)], text=True)
        print('Merged manifest policy inventory:', json.dumps(manifest_inventory(xml),
                                                             ensure_ascii=True), flush=True)
        entry = verify_manifest(xml, dump)
        with zipfile.ZipFile(args.apk) as archive:
            if archive.namelist().count(entry) != 1:
                raise RuntimeError('Refuse: decoded backup rules absent or ambiguous in APK')
        rule_xml = subprocess.check_output([args.apkanalyzer, 'resources', 'xml',
                                            '--file', entry, str(args.apk)], text=True)
        verify_backup_rules(rule_xml)
        scan_apk(args.apk)
        subprocess.run([args.apksigner, 'verify', str(args.apk)], check=True)
        verifier = Path(__file__).with_name('VerifyLocalQaSignature.java')
        subprocess.run([args.java, '-cp', args.apksig_jar, str(verifier),
                        str(args.apk), args.expected_signer_sha256], check=True)
        if hashlib.sha256(args.apk.read_bytes()).hexdigest() != digest:
            raise RuntimeError('Refuse: APK changed during verification')
        print('PASS: exact package, permissions, components, backup rules and APK marker scan')
        print('APK SHA256:', digest)


if __name__ == '__main__':
    cli()
