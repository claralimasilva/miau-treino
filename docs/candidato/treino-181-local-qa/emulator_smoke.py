#!/usr/bin/env python3
"""Offline UI gate for exact staged APK; fresh hosted emulator only."""
import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ET
from pathlib import Path

PACKAGE = 'com.clara.miautreino.localqa'
ACTIVITY = PACKAGE + '/com.clara.miautreino.MainActivity'


def adb(*args):
    return subprocess.check_output(['adb', *map(str, args)], text=True, timeout=45).strip()


def snapshot():
    adb('shell', 'uiautomator', 'dump', '/sdcard/treino-qa-window.xml')
    return ET.fromstring(adb('shell', 'cat', '/sdcard/treino-qa-window.xml'))


def labels(node):
    return [part.strip() for field in ('text', 'content-desc')
            for part in node.get(field, '').splitlines() if part.strip()]


def find(label, attempts=12, scroll=False):
    for _ in range(attempts):
        root = snapshot()
        for node in root.iter('node'):
            if label in labels(node):
                numbers = list(map(int, re.findall(r'\d+', node.get('bounds', ''))))
                if len(numbers) == 4 and numbers[2] > numbers[0] and numbers[3] > numbers[1]:
                    return numbers
        if scroll:
            size = list(map(int, re.findall(r'\d+', adb('shell', 'wm', 'size').splitlines()[-1])))
            w, h = size[-2:]
            adb('shell', 'input', 'swipe', w//2, h*3//4, w//2, h//3, 400)
        time.sleep(1)
    raise RuntimeError('Missing required QA UI state: ' + label)


def tap(label, scroll=False):
    x1, y1, x2, y2 = find(label, scroll=scroll)
    adb('shell', 'input', 'tap', (x1+x2)//2, (y1+y2)//2)
    time.sleep(1)


def alive():
    if not adb('shell', 'pidof', PACKAGE):
        raise RuntimeError('QA app process stopped')
    current = adb('shell', 'dumpsys', 'activity', 'activities')
    if not any(PACKAGE in line and ('topResumedActivity' in line or 'mResumedActivity' in line)
               for line in current.splitlines()):
        raise RuntimeError('QA app is not foreground')


def launch():
    adb('shell', 'am', 'start', '-W', '-n', ACTIVITY)
    time.sleep(5)
    alive()


def main():
    apk = Path(sys.argv[1])
    adb('shell', 'cmd', 'connectivity', 'airplane-mode', 'enable')
    adb('shell', 'svc', 'wifi', 'disable')
    adb('shell', 'svc', 'data', 'disable')
    if adb('shell', 'settings', 'get', 'global', 'airplane_mode_on') != '1':
        raise RuntimeError('Airplane mode not confirmed')
    if adb('shell', 'settings', 'get', 'global', 'wifi_on') != '0':
        raise RuntimeError('Wi-Fi not confirmed off')
    if adb('shell', 'pm', 'list', 'packages', PACKAGE):
        raise RuntimeError('Expected fresh disposable QA installation')
    if 'Success' not in adb('install', str(apk)):
        raise RuntimeError('Installation failed')
    adb('logcat', '-c')
    launch()
    tap('Acessar Conta Miau')
    find('QA LOCAL • sem Conta Miau')
    find('Apenas dados fictícios. Não sincroniza com a nuvem.')
    tap('Voltar ao Welcome')
    tap('Continuar sem conta')
    tap('Agora não')
    find('Miau Treino • QA LOCAL')
    tap('Ajustes')
    find('QA LOCAL • sem Conta Miau', scroll=True)
    tap('Backup em arquivo', scroll=True)
    find('Importação desativada na cópia de teste', scroll=True)
    tap('Sobre o Miau Treino', scroll=True)
    find('Atualizações desativadas nesta cópia de teste', scroll=True)
    adb('shell', 'am', 'force-stop', PACKAGE)
    adb('shell', 'am', 'start', '-W', '-n', ACTIVITY)
    # Android may show optional notifications permission on second start.
    time.sleep(4)
    root = snapshot()
    if any('permissioncontroller' in n.get('package', '') for n in root.iter('node')):
        adb('shell', 'input', 'keyevent', 'KEYCODE_BACK')
    find('Miau Treino • QA LOCAL')
    alive()
    if adb('shell', 'settings', 'get', 'global', 'airplane_mode_on') != '1':
        raise RuntimeError('Airplane mode changed')
    if adb('shell', 'settings', 'get', 'global', 'wifi_on') != '0':
        raise RuntimeError('Wi-Fi changed')
    logs = adb('logcat', '-d', '-s', 'AndroidRuntime:E')
    if 'Process: ' + PACKAGE in logs:
        raise RuntimeError('AndroidRuntime reported a QA crash')
    print('PASS: exact APK fresh install, account/backup/update disabled in UI, offline local restart')


if __name__ == '__main__':
    main()
