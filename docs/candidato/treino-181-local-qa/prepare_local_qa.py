#!/usr/bin/env python3
"""Prepare a throwaway Android-only QA source from the exact reviewed #181.

No network, credentials, builds, deployment or edits to the source checkout.
Run only in an isolated directory; the original app must remain installed.
"""
import argparse
import hashlib
import io
import re
import subprocess
import tarfile
import xml.etree.ElementTree as ET
from pathlib import Path

BASE = '5e044e59dfbb42b26c3165c5db0f1db7dcb37899'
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
    text = once(text, 'applicationId = "com.clara.miautreino"',
                'applicationId = "' + APP_ID + '"')
    text = once(text, 'val releaseKeystorePath = System.getenv("ANDROID_KEYSTORE_PATH")',
                'val releaseKeystorePath: String? = null')
    text = once(text, 'val hasReleaseSigning = !releaseKeystorePath.isNullOrBlank()',
                'val hasReleaseSigning = false')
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
    app.attrib.pop(ANDROID+'dataExtractionRules', None)
    app.set(ANDROID+'debuggable', 'false')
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
    edit(target, 'lib/reports_screen.dart', reports_dart)
    edit(target, 'lib/share_workout_card.dart', sharing_dart)
    edit(target, 'lib/main.dart', main_dart)
    edit(target, 'lib/cloud_client.dart', cloud_client)
    edit(target, 'lib/miau_oauth_config.dart', lambda s: once(
        s, "const trainingOAuthEnabled = bool.fromEnvironment('MIAU_OAUTH_ENABLED');",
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
    (target / 'QA_LOCAL_PREPARED').write_text(BASE + '\n' + APP_ID + '\n')
    print('PREPARED ONLY (not built):', target)


def verify_manifest(xml):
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
            or app.get(ANDROID+'dataExtractionRules') is not None
            or app.get(ANDROID+'debuggable') not in (None, 'false')):
        raise RuntimeError('Refuse: Android backup/restore/debug not blocked')
    if app.get(ANDROID+'name') not in (None, 'android.app.Application'):
        raise RuntimeError('Refuse: unreviewed Application class')
    permissions = {x.get(ANDROID+'name') for x in m
                   if x.tag.startswith('uses-permission')}
    unexpected = permissions - LOCAL_PERMISSION_ALLOWLIST
    if unexpected:
        raise RuntimeError('Refuse: unreviewed requested permission')
    for declaration in m.findall('permission'):
        if (declaration.get(ANDROID+'name') != APP_ID+'.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION'
                or declaration.get(ANDROID+'protectionLevel') != 'signature'):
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
    print('PASS: isolated package / label / backup / exact permission and component allowlists')


def verify_signer(certs, expected):
    if not re.fullmatch(r'[a-f0-9]{64}', expected):
        raise RuntimeError('Refuse: expected disposable signer SHA256 invalid')
    signers = re.findall(r'^Signer #([0-9]+) certificate SHA-256 digest: ([a-fA-F0-9]{64})$',
                         certs, re.MULTILINE)
    if len(signers) != 1 or signers[0][0] != '1' or signers[0][1].lower() != expected:
        raise RuntimeError('Refuse: APK must have exactly the preselected disposable signer')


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
    a.add_argument('--expected-signer-sha256', required=True)
    args = p.parse_args()
    if args.command == 'prepare':
        archived_overlay(args.source, args.target)
    else:
        # Parse the manifest directly from these exact APK bytes, not a
        # caller-supplied XML that could refer to a different artifact.
        xml = subprocess.check_output([args.apkanalyzer, 'manifest', 'print',
                                       str(args.apk)], text=True)
        verify_manifest(xml)
        certs = subprocess.check_output([args.apksigner, 'verify', '--print-certs',
                                         str(args.apk)], text=True)
        verify_signer(certs, args.expected_signer_sha256)
        print('APK SHA256:', hashlib.sha256(args.apk.read_bytes()).hexdigest())


if __name__ == '__main__':
    cli()
