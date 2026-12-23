#!/usr/bin/env python3
"""Assemble "AirPods Max Diagnostics.app" + deterministic zip; assert identity gate
(AGENTS.md §13: About/Dock/menu/Get Info identity is the product's,
both version strings equal, no runtime version in identity keys).
macOS (estate CI): clang ObjC x86_64 -mmacosx-version-min=10.13,
ad-hoc sign, otool/vtool read-back. Linux: portable gates only,
saying so — the Mach-O is a CI product."""
import hashlib, os, plistlib, shutil, struct, subprocess, sys, zipfile
from pathlib import Path
ROOT=Path(__file__).resolve().parent.parent
VERSION="apd-test-8"; NAME="AirPods Max Diagnostics"; EXE="AirPodsMaxDiag"
BUNDLE_ID="com.detroitautomationacademy.airpodsmaxdiag"; MINOS="10.13"
DIST=ROOT/"dist"; APP=DIST/f"{NAME}.app"; ZIP=DIST/f"{EXE}-{VERSION}.zip"
SOURCES=['src/main.m','src/apdcore.c','src/apdcore.h']
FRAMEWORKS=['Cocoa','IOBluetooth']
PASS=FAIL=0
def gate(name,ok,detail=""):
    global PASS,FAIL
    if ok: PASS+=1; print(f"PASS {name} {detail}")
    else: FAIL+=1; print(f"FAIL {name} {detail}")
def run(*args,**kw): return subprocess.run(args,capture_output=True,text=True,**kw)
def main():
    darwin=sys.platform=="darwin"
    if DIST.exists(): shutil.rmtree(DIST)
    (APP/"Contents/MacOS").mkdir(parents=True)
    (APP/"Contents/Resources").mkdir(parents=True)
    exe=APP/f"Contents/MacOS/{EXE}"
    if darwin:
        cmd=["clang","-fobjc-arc","-Wall","-Wextra","-O2",
             "-arch","x86_64",f"-mmacosx-version-min={MINOS}"]
        for f in FRAMEWORKS: cmd+=["-framework",f]
        cmd+=[str(ROOT/s) for s in SOURCES if s.endswith((".m",".c"))]
        cmd+=["-o",str(exe)]
        r=run(*cmd)
        gate("build",r.returncode==0,r.stderr.strip()[:400])
        if r.returncode: return 1
    else:
        exe.write_bytes(b"CI-BUILD-PLACEHOLDER: Mach-O built on macOS CI\n")
        print("NOTE linux: portable gates only; Mach-O is a CI product")
    shutil.copy(ROOT/"packaging/Info.plist",APP/"Contents/Info.plist")
    shutil.copy(ROOT/"packaging/AirPodsMaxDiag.sdef",
                APP/"Contents/Resources/AirPodsMaxDiag.sdef")
    shutil.copy(ROOT/"LICENSE-ACADEMY.txt",
                APP/"Contents/Resources/LICENSE-ACADEMY.txt")
    r=run(sys.executable,str(ROOT/"tools/make-icon.py"),
          str(APP/f"Contents/Resources/{EXE}.icns"))
    gate("icon-generated",r.returncode==0,r.stdout.strip())
    os.chmod(exe,0o755)
    if darwin:
        r=run("codesign","--force","--sign","-",str(APP))
        gate("adhoc-sign",r.returncode==0,r.stderr.strip()[:200])
        r=run("codesign","--verify","--strict",str(APP))
        gate("codesign-verify",r.returncode==0,r.stderr.strip()[:200])
    plist=plistlib.loads((APP/"Contents/Info.plist").read_bytes())
    gate("plist-name",plist.get("CFBundleName")==NAME)
    gate("plist-display-name",plist.get("CFBundleDisplayName")==NAME)
    gate("plist-executable",plist.get("CFBundleExecutable")==EXE)
    gate("plist-identifier",plist.get("CFBundleIdentifier")==BUNDLE_ID)
    gate("plist-short-version",plist.get("CFBundleShortVersionString")==VERSION)
    gate("plist-version",plist.get("CFBundleVersion")==VERSION)
    gate("plist-versions-equal",
         plist.get("CFBundleVersion")==plist.get("CFBundleShortVersionString"))
    gate("plist-getinfo",plist.get("CFBundleGetInfoString")==f"{NAME} {VERSION}")
    gate("plist-min-system",plist.get("LSMinimumSystemVersion")==MINOS)
    gate("plist-icon-file",plist.get("CFBundleIconFile")==EXE)
    gate("plist-mic-usage",bool(plist.get("NSMicrophoneUsageDescription")))
    gate("plist-speech-usage",bool(plist.get("NSSpeechRecognitionUsageDescription")))
    gate("plist-applescript",plist.get("NSAppleScriptEnabled") is True and
         plist.get("OSAScriptingDefinition")=="AirPodsMaxDiag.sdef")
    gate("plist-no-runtime-identity",
         not any(k in plist for k in ("JVMVersion","JavaVersion","LSEnvironment")))
    icon=(APP/f"Contents/Resources/{EXE}.icns").read_bytes()
    gate("icon-icns-magic",icon[:4]==b"icns" and
         struct.unpack(">I",icon[4:8])[0]==len(icon),f"{len(icon)} B")
    gate("sdef-present",
         (APP/"Contents/Resources/AirPodsMaxDiag.sdef").exists())
    gate("license-present",
         (APP/"Contents/Resources/LICENSE-ACADEMY.txt").exists())
    gate("executable-bit",os.access(exe,os.X_OK))
    if darwin:
        r=run(str(exe),"--version")
        gate("version-output",r.returncode==0 and
             r.stdout.strip()==f"{NAME} {VERSION}",r.stdout.strip())
        r=run(str(exe),"--selftest")
        gate("selftest",r.returncode==0,r.stdout.strip()[:160])
        data=exe.read_bytes()
        gate("macho-magic",data[:4]==b"\xcf\xfa\xed\xfe",data[:4].hex())
        gate("macho-arch-x86_64",
             struct.unpack("<I",data[4:8])[0]==0x01000007)
        r=run("vtool","-show-build",str(exe))
        print("vtool:",r.stdout.strip().replace("\n"," | "))
        gate("vtool-minos",f"minos {MINOS}" in r.stdout or f"version {MINOS}" in r.stdout)
        r=run("otool","-L",str(exe))
        gate("links-iobluetooth","IOBluetooth" in r.stdout)
    def build_zip(path):
        entries=[]
        for p in sorted(APP.rglob("*")):
            if p.is_file(): entries.append((str(p.relative_to(DIST)),p))
        for rel in SOURCES+["build.sh","README.md","LICENSE-ACADEMY.txt",
                            "tests/run-tests.sh","tools/make-icon.py",
                            "tools/package.py","packaging/Info.plist",
                            "packaging/AirPodsMaxDiag.sdef"]:
            entries.append((f"source/{rel}",ROOT/rel))
        for p in sorted((ROOT/"tests").glob("test_*.c")):
            entries.append((f"source/tests/{p.name}",p))
        with zipfile.ZipFile(path,"w",zipfile.ZIP_DEFLATED,compresslevel=9) as z:
            for arc,p in sorted(entries):
                info=zipfile.ZipInfo(arc,date_time=(2026,12,22,0,0,0))
                info.compress_type=zipfile.ZIP_DEFLATED
                mode=0o755 if arc.endswith(f"Contents/MacOS/{EXE}") else 0o644
                info.external_attr=mode<<16
                z.writestr(info,p.read_bytes())
    build_zip(ZIP)
    again=DIST/"rebuild-check.zip"; build_zip(again)
    gate("zip-deterministic",
         hashlib.sha256(ZIP.read_bytes()).digest()==
         hashlib.sha256(again.read_bytes()).digest())
    again.unlink()
    with zipfile.ZipFile(ZIP) as z: names=z.namelist()
    gate("zip-app-executable",f"{NAME}.app/Contents/MacOS/{EXE}" in names)
    gate("zip-source-included","source/src/main.m" in names)
    blob=ZIP.read_bytes()
    print(f"artifact {ZIP.name} {len(blob)} B sha256 {hashlib.sha256(blob).hexdigest()}")
    print(f"gate: {PASS} passed, {FAIL} failed, {PASS+FAIL} total")
    return 1 if FAIL else 0
if __name__=="__main__": sys.exit(main())
