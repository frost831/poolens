"""Single disposable GitHub-hosted machine; exact-name outage, no TLS intercept or production hook."""
import hashlib, ipaddress, json, os, pathlib, plistlib, socket, subprocess as sp, sys, tempfile, time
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
warm=os.environ["WARM"];cold=os.environ["COLD"]
require(warm!=cold,"need physically separate simulator data stores")

def run(*a,timeout=75,**kw):
    return sp.run(list(map(str,a)),check=True,timeout=timeout,**kw)
def capture(*a,**kw):return run(*a,stdout=sp.PIPE,**kw).stdout
def sim(*a,**kw):return run("xcrun","simctl",*a,**kw)
def boot(d):sim("boot",d,timeout=75);sim("bootstatus",d,"-b",timeout=300)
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
    # A Photos daemon timeout must not suppress the independent networking proof.
    seed="testWarmPublicManualAssets";all_results[seed]=test(seed,warm)
    record()
    sim("shutdown",warm)
    with outage() as restore:
        boot(warm)
        warmtest="testWarmOfflineManualLookup";all_results[warmtest]=test(warmtest,warm)
        record()
        sim("shutdown",warm)
        boot(cold);sim("install",cold,app)
        coldtest="testColdOfflineThenOnlineRetry"
        # The cold test proves the origin is unreachable before the host restores
        # access. It taps the SAME visible native retry button after a fresh probe.
        p=sp.Popen(dialog(coldtest,cold))
        try:
            limit=time.monotonic()+250
            while time.monotonic()<limit and p.poll() is None:
                runner=sp.run(["xcrun","simctl","get_app_container",cold,"com.splashlens.qa.simulation.xctrunner","data"],
                              capture_output=True,text=True,timeout=12)
                if runner.returncode==0:
                    root=pathlib.Path(runner.stdout.strip()).resolve(strict=True)
                    require(cold in root.parts and root.name!="" and "Application" in root.parts,"unexpected test-runner container")
                    d=root/"tmp"
                    msg=d/"fieldtools-cold-proof"
                    if msg.is_file() and msg.read_text()=="cold-failure-visible":
                        restore()
                        with (d/"fieldtools-network-restored").open("x") as f:f.write("live")
                        break
                time.sleep(2)
            all_results[coldtest]=p.wait(timeout=100)==0
        finally:
            if p.poll() is None:p.terminate();p.wait(timeout=15)
    record()
    gallery="testOnePublicPhotoSelectedLocally"
    try:
        # Initialize Photos on this job's cold throwaway device and permit it
        # to finish first-run setup. No Apple ID, sync, or app permission grant.
        sim("launch",cold,"com.apple.mobileslideshow",timeout=40)
        sim("addmedia",cold,str(pathlib.Path("ios/Assets.xcassets/AppIcon.appiconset/Icon-20@2x.png").resolve(strict=True)),timeout=150)
        all_results["fixtureImported"]=True;record()
        all_results[gallery]=test(gallery,cold)
    except (sp.CalledProcessError,sp.TimeoutExpired) as e:
        all_results["fixtureImported"]=False; all_results[gallery]=False
        print("Synthetic fixture not ready:",type(e).__name__,flush=True)
    print(json.dumps(all_results))
    record()
    require(all(all_results.values()),"one or more actual candidate checks failed")

if __name__=="__main__":main()
