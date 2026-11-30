"""Single disposable GitHub-hosted machine; exact-name outage, no TLS intercept or production hook."""
import hashlib, ipaddress, json, os, pathlib, plistlib, re, socket, subprocess as sp, sys, tempfile, time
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
        root=pathlib.Path(capture("xcrun","simctl","get_app_container",cold,runner_id,"data",timeout=60).decode().strip()).resolve(strict=True)
        require(cold in root.parts and root.parent.name=="Application" and re.fullmatch(r"[0-9A-Fa-f-]{36}",root.name),
                "unexpected data container for the disposable cold test runner")
        marker=root/"tmp"/"fieldtools-cold-proof"
        require(not marker.exists(),"not a fresh cold test-runner container")
        p=sp.Popen(dialog(coldtest,cold))
        try:
            require(re.fullmatch(r"[0-9A-Fa-f-]{36}",cold),"unexpected created device ID")
            # Read ONLY the one new throwaway device's narrowly named test marker.
            # Concurrent simctl RPCs previously wedged during XCTest installation.
            limit=time.monotonic()+320
            while time.monotonic()<limit and p.poll() is None:
                if marker.exists():
                    msg=marker
                    require(msg.resolve(strict=True)==msg and msg.is_file() and msg.stat().st_size==20
                            and msg.read_bytes()==b"cold-failure-visible","invalid cold-device witness")
                    restore()
                    with msg.with_name("fieldtools-network-restored").open("x") as f:f.write("live")
                    break
                time.sleep(2)
            all_results[coldtest]=p.wait(timeout=100)==0
        except sp.TimeoutExpired:
            print("Cold test timed out before the complete offline/retry witness",flush=True)
            all_results[coldtest]=False
        finally:
            if p.poll() is None:p.terminate();p.wait(timeout=15)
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
