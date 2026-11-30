"""Single disposable GitHub-hosted machine; exact-name outage, no TLS intercept or production hook."""
import hashlib, ipaddress, json, os, pathlib, plistlib, pty, re, select, socket, subprocess as sp, sys, tempfile, time
from contextlib import contextmanager

def require(ok,msg):
    if not ok: raise RuntimeError(msg)
require(os.environ.get("GITHUB_ACTIONS")=="true" and os.environ.get("RUNNER_ENVIRONMENT")=="github-hosted"
        and os.environ.get("GITHUB_REPOSITORY")=="frost831/poolens"
        and os.environ.get("GITHUB_REF")=="refs/heads/qa/fieldtools20-isolated-acceptance", "refuses shared/local hosts")
tmp=pathlib.Path(os.environ["RUNNER_TEMP"]).resolve(strict=True)
require(str(tmp).startswith("/Users/runner/"),"unexpected host")
safe=tmp/"public-proof"
safe.mkdir(mode=0o700,exist_ok=True)
host="app.splashlens.com"
project="qa/native/Acceptance.xcodeproj"
app=tmp/"app/Build/Products/Debug-iphonesimulator/SplashLens.app"
cold=os.environ["COLD"]
case=os.environ["CASE"]
require(case in ("cold","gallery","warm"),"unknown acceptance case")

def run(*a,timeout=75,**kw):
    return sp.run(list(map(str,a)),check=True,timeout=timeout,**kw)
def capture(*a,**kw):return run(*a,stdout=sp.PIPE,**kw).stdout
def sim(*a,**kw):return run("xcrun","simctl",*a,**kw)
def boot(d):sim("boot",d,timeout=75);sim("bootstatus",d,"-b",timeout=300)
def checked_install(d, package, bundle):
    require(d==cold and re.fullmatch(r"[0-9A-Fa-f-]{36}",d),"wrong disposable simulator")
    expected=plistlib.loads((package/"Info.plist").read_bytes())
    require(expected["CFBundleIdentifier"]==bundle,"install input ID mismatch")
    for attempt in (1,2):
        try: sim("install",d,package,timeout=180)
        except (sp.CalledProcessError,sp.TimeoutExpired) as e:
            print("install RPC",attempt,type(e).__name__,"; checking actual installed app",flush=True)
        try:
            raw=capture("xcrun","simctl","get_app_container",d,bundle,"app",timeout=30)
            installed=pathlib.Path(raw.decode().strip()).resolve(strict=True)
            require(d in installed.parts and installed.suffix==".app","wrong installed location")
            actual=plistlib.loads((installed/"Info.plist").read_bytes())
            require(all(actual.get(k)==expected[k] for k in ("CFBundleIdentifier","CFBundleVersion")),"wrong installed build")
            return
        except (sp.CalledProcessError,sp.TimeoutExpired,FileNotFoundError):
            if attempt==2: raise
            sim("bootstatus",d,"-b",timeout=90)
def dialog(name,device):
    return ["xcodebuild","-project",project,"-scheme","Acceptance","-destination","id="+device,
            "-derivedDataPath",str(tmp/"extra"),"-parallel-testing-enabled","NO","-resultBundlePath",str(tmp/(name+".xcresult")),
            "-only-testing:SplashLensRoundTripAcceptanceUITests/SplashLensRoundTripUITests/"+name,
            "CODE_SIGNING_ALLOWED=NO","test-without-building"]
def test(name,device):
    try: run(*dialog(name,device),timeout=280); return True
    except (sp.CalledProcessError,sp.TimeoutExpired): return False

def cold_witness(name,restore):
    """Restore after XCTest records the actual accessible retry, not a speculative data-container path."""
    master,slave=pty.openpty()
    try:
        command=sp.Popen(dialog(name,cold),stdout=slave,stderr=slave,stdin=sp.DEVNULL)
    finally:
        os.close(slave)
    witnessed=False
    pending=b""
    try:
        end=time.monotonic()+320
        while time.monotonic()<end:
            if not select.select([master],[],[],1)[0]:
                if command.poll() is not None:break
                continue
            try:chunk=os.read(master,32768)
            except OSError as err:
                if err.errno==5:break  # PTY closed by xcodebuild.
                raise
            if not chunk:break
            pending+=chunk
            while b"\n" in pending:
                line,pending=pending.split(b"\n",1); line=line.rstrip(b"\r")
                print(line.decode("utf-8","replace"),flush=True)
                # A single test on a newly created anonymous simulator. XCTest
                # emits this EXACT line after both the off-origin and retry UI
                # assertions. Do not match source text, client data or summaries.
                if re.fullmatch(rb"\s*t\s*=\s*[0-9.]+s\s+Added attachment named 'public-qa-cold-offline-retry'\s*",line):
                    require(not witnessed,"duplicate XCTest cold witness")
                    restore();witnessed=True
            require(len(pending)<1024*1024,"unexpected xcodebuild line length")
        status=command.wait(timeout=10)
        return status==0 and witnessed
    finally:
        os.close(master)
        if command.poll() is None:command.terminate();command.wait(timeout=15)

def flush():
    run("sudo","-n","dscacheutil","-flushcache")
    run("sudo","-n","killall","-HUP","mDNSResponder")

@contextmanager
def outage():
    # Modify only the disposable runner's name lookup for this one public app;
    # reserve the closed loopback endpoint and prove both v4/v6 fail closed.
    hp=pathlib.Path("/etc/hosts")
    original=hp.read_bytes()
    require(not any(host.encode() in line.split(b"#",1)[0].split() for line in original.splitlines()),"existing host rule")
    marker=b"\n# temporary Field Tools offline acceptance\n127.0.0.1 app.splashlens.com\n::1 app.splashlens.com\n"
    for addr in ("127.0.0.1","::1"):
        with socket.socket(socket.AF_INET if addr=="127.0.0.1" else socket.AF_INET6) as s:
            s.settimeout(1);require(s.connect_ex((addr,443))!=0,"loopback TLS is not closed")
    restored=False
    def restore():
        nonlocal restored
        if restored:return
        require(hp.read_bytes()==original+marker,"unexpected concurrent hosts-file change; do not overwrite")
        run("sudo","-n","/usr/bin/tee","/etc/hosts",input=original,stdout=sp.DEVNULL)
        require(hp.read_bytes()==original,"hosts restore mismatch")
        flush(); restored=True
    try:
        run("sudo","-n","/usr/bin/tee","-a","/etc/hosts",input=marker,stdout=sp.DEVNULL);flush()
        require(all(ipaddress.ip_address(x[4][0]).is_loopback for x in socket.getaddrinfo(host,443)), "host isolation failed")
        yield restore
    finally:
        if hp.read_bytes()==original: pass
        else: restore()

def main():
    all_results={}
    def record(): (safe/"case-results.json").write_text(json.dumps(all_results,indent=2)+"\n")
    # The online seed and real blocked-origin warm lookup already passed in
    # 46483855375. Do not repeat those cases or use their cached data here.
    # Separate hosts, one newly created device each. Installed, never launched.
    checked_install(cold,app,"com.splashlens.app")
    if case=="warm":
        # The native cache/retry interaction changed in 8e254b0. Revalidate the
        # new binary without seeding or accessing the independent cold device.
        seed_case="testWarmPublicManualAssets"; offline_case="testWarmOfflineManualLookup"
        all_results[seed_case]=test(seed_case,cold);record()
        require(all_results[seed_case],"online seed did not reach the real manual lookup")
        with outage():
            all_results[offline_case]=test(offline_case,cold)
        record()
        require(all_results[offline_case],"new candidate did not retain a useful warm offline shell")
        return
    if case=="gallery":
        from seed_fixture import seed
        all_results["fixtureImported"]=False;record()
        seed(cold,tmp,checked_install)
        all_results["fixtureImported"]=True;record()
        gallery="testOnePublicPhotoSelectedLocally"
        all_results[gallery]=test(gallery,cold);record()
        require(all_results[gallery],"real picker selection/local decoded result not proven")
        return
    runner_id="com.splashlens.qa.simulation.xctrunner"
    matches=[p.parent for p in (tmp/"extra/Build/Products").glob("Debug-iphonesimulator/*-Runner.app/Info.plist")
             if plistlib.loads(p.read_bytes()).get("CFBundleIdentifier")==runner_id]
    require(len(matches)==1,"expected one compiled acceptance runner with the reviewed ID")
    checked_install(cold,matches[0],runner_id)
    with outage() as restore:
        coldtest="testColdOfflineThenOnlineRetry"
        # The cold test proves the origin is unreachable before the host restores
        # access. It taps the SAME visible native retry button after a fresh probe.
        all_results[coldtest]=cold_witness(coldtest,restore)
    record()
    if not all_results[coldtest]:
        # Supplement the named anonymous screenshot. No raw OS log is retained
        # or printed. A missing log entry is not proof of a missing callback.
        events=("didFailProvisionalLoad","didFailLoad","didFinishLoad","didCommitLoad")
        pred='subsystem BEGINSWITH "com.apple.WebKit" AND ('+' OR '.join(
            'eventMessage CONTAINS[c] "'+s+'"' for s in events)+')'
        try:
            raw=capture("xcrun","simctl","spawn",cold,"log","show","--style","compact",
                        "--last","6m","--info","--predicate",pred,timeout=35).decode(errors="replace")
            safe_counts={s:sum(s.lower() in line.lower() for line in raw.splitlines()
                               if "Filtering the log" not in line) for s in events}
            (safe/"cold-webkit-counts.json").write_text(json.dumps(safe_counts)+"\n")
        except (sp.SubprocessError,OSError):
            print("Optional sanitized WebKit counts unavailable",flush=True)
    require(all(all_results.values()),"one or more actual candidate checks failed")

if __name__=="__main__":main()
