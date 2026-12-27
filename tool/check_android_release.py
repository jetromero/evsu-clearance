"""Validate Android identity/config and finished APK metadata; print no client keys."""
import argparse
import json
from pathlib import Path
import re
import subprocess
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
PACKAGE = 'ph.edu.evsu.evsu_clearance'
ANDROID = '{http://schemas.android.com/apk/res/android}'


def check(apk=None, aapt=None):
    manifest = ET.parse(ROOT / 'android/app/src/main/AndroidManifest.xml').getroot()
    permissions = {p.get(ANDROID + 'name') for p in manifest.findall('uses-permission')}
    for name in ('INTERNET', 'POST_NOTIFICATIONS'):
        if 'android.permission.' + name not in permissions:
            raise ValueError('Missing main manifest permission: ' + name)
    app = manifest.find('application')
    if app.get(ANDROID + 'icon') != '@mipmap/ic_launcher':
        raise ValueError('Unexpected launcher icon.')
    gradle = (ROOT / 'android/app/build.gradle.kts').read_text(encoding='utf-8')
    for setting in ('namespace', 'applicationId'):
        if not re.search(setting + r'\s*=\s*"' + re.escape(PACKAGE) + '"', gradle):
            raise ValueError('Unexpected Android package setting.')
    for density in ('mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi'):
        if not (ROOT / f'android/app/src/main/res/mipmap-{density}/ic_launcher.png').is_file():
            raise ValueError('Missing launcher icon density.')
    strings = ET.parse(ROOT / 'android/app/src/main/res/values/strings.xml').getroot()
    if strings.find("string[@name='app_name']").text != 'EVSU Clearance':
        raise ValueError('Unexpected app name.')
    firebase = json.loads((ROOT / 'android/app/google-services.json').read_text(encoding='utf-8'))
    if not any(c.get('client_info', {}).get('android_client_info', {}).get('package_name') == PACKAGE
               for c in firebase.get('client', [])):
        raise ValueError('Firebase client does not match the Android package.')
    version = re.search(r'^version:\s*([\w.]+)\+(\d+)\s*$',
                        (ROOT / 'pubspec.yaml').read_text(), re.M)
    if not version:
        raise ValueError('Use version: name+build in pubspec.yaml.')
    if apk:
        output = subprocess.check_output([aapt, 'dump', 'badging', str(apk)], encoding='utf-8')
        if not re.search(r"package: name='" + re.escape(PACKAGE) + r"' versionCode='" + version[2] +
                         r"' versionName='" + re.escape(version[1]) + "'", output):
            raise ValueError('APK package/version does not match the source.')
        if "application-label:'EVSU Clearance'" not in output or 'application-icon-' not in output:
            raise ValueError('APK name or icon missing.')
        for name in ('INTERNET', 'POST_NOTIFICATIONS'):
            if "name='android.permission." + name + "'" not in output:
                raise ValueError('APK missing permission: ' + name)
        if 'application-debuggable' in output:
            raise ValueError('APK is debuggable.')
    print('Android identity, permissions, Firebase client and version checks passed: ' + version[1] + '+' + version[2])


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--apk', type=Path)
    parser.add_argument('--aapt')
    args = parser.parse_args()
    try:
        check(args.apk, args.aapt)
    except (ValueError, OSError, KeyError, ET.ParseError, subprocess.CalledProcessError):
        raise SystemExit('Android release validation failed. Check manifest, Firebase client, version and APK metadata.')
