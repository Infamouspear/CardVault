import hashlib, os, re, shutil, subprocess
from pathlib import Path
version, build = re.search(r'^version:\s*(\d+\.\d+\.\d+)\+(\d+)',Path('pubspec.yaml').read_text(),re.M).groups()
ref=os.environ.get('GITHUB_REF_NAME','')
if os.environ.get('GITHUB_REF_TYPE')=='tag' and ref!='v'+version: raise SystemExit('Tag/pubspec mismatch')
sdk=Path(os.environ.get('ANDROID_HOME',os.environ.get('ANDROID_SDK_ROOT','')))
build_tools=sorted((sdk/'build-tools').iterdir(),key=lambda p: [int(n) if n.isdigit() else 0 for n in p.name.split('.')])[-1]
apk=Path('build/app/outputs/flutter-apk/app-release.apk')
aapt=subprocess.check_output([str(build_tools/'aapt'),'dump','badging',str(apk)],text=True)
if not re.search(r"package: name='com.cardvault.cardvault' versionCode='"+build+r"' versionName='"+re.escape(version)+r"'",aapt):raise SystemExit('APK identity/version mismatch')
certificate=subprocess.check_output([str(build_tools/'apksigner'),'verify','--print-certs',str(apk)],text=True)
matches=re.findall(r'SHA-?256(?: digest)?:\s*([0-9a-fA-F:]{64,95})',certificate,re.I)
if not matches:
 print(re.sub(r'[0-9a-fA-F]{32,}', '<redacted-fingerprint>', certificate))
 raise SystemExit('APK signer returned no readable SHA-256 certificate fingerprint')
actual=matches[0].replace(':','').lower()
if actual!=os.environ.get('EXPECTED_CERT','').replace(':','').lower():raise SystemExit('APK certificate does not match the existing installed identity')
Path('dist').mkdir(exist_ok=True)
shutil.copyfile(apk,Path('dist')/f'CardVault-{version}-android.apk')
print('Compatible signed Android APK verified.')
