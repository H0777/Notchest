#!/usr/bin/env python3
"""Measure three independent, non-interactive macOS release builds on synthetic data."""
from pathlib import Path
import argparse, ctypes, datetime, json, plistlib, shutil, subprocess, tempfile, time, uuid

root = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--seconds", type=int, default=300, help="Seconds per sample window")
parser.add_argument("--windows", type=int, default=3)
args = parser.parse_args()
assert args.seconds > 0 and args.windows > 0
libproc = ctypes.CDLL("/usr/lib/libproc.dylib")
timebase = (ctypes.c_uint32 * 2)()
if ctypes.CDLL(None).mach_timebase_info(ctypes.byref(timebase)) != 0:
    raise RuntimeError("Cannot read the Mach clock timebase")
seconds_per_tick = timebase[0] / timebase[1] / 1e9


class Usage(ctypes.Structure):
    # rusage_info_v0 from sys/resource.h
    _fields_ = [("uuid", ctypes.c_ubyte * 16)] + [(key, ctypes.c_uint64) for key in
              ["user", "system", "idle", "interrupt", "pageins", "wired", "rss", "footprint", "start", "exit"]]


def sample(process):
    data = Usage()
    if process.poll() is not None or libproc.proc_pid_rusage(process.pid, 0, ctypes.byref(data)):
        raise RuntimeError("Could not sample QA process")
    return data


def build(work):
    for folder in ("Sources", "Vendor", "Tests", "Resources"):
        shutil.copytree(root/folder, work/folder)
    for file in ("Package.swift", "build.sh"):
        shutil.copy2(root/file, work/file)
    swift = work/"Sources/Notchest/NotchestApp.swift"
    source = swift.read_text()
    # Never show the QA panels, register global shortcuts, or inspect the user's logs.
    for call in ["setupMenu()", "setupHotKey()", "installEventMonitoring()", "model.weather.start()"]:
        line = "        " + call + "\n"
        assert line in source
        source = source.replace(line, "", 1)
    line = "        panel.orderFrontRegardless()"
    assert line in source
    source = source.replace(line, """        panel.ignoresMouseEvents = true
        panel.alphaValue = 0.001
        panel.setFrameOrigin(NSPoint(x: -50000, y: -50000))
        panel.orderFrontRegardless()""", 1)
    source = source.replace("        setupPanel()\n", """        precondition(Bundle.main.bundleIdentifier?.hasPrefix("dev.notchest.benchmark.") == true)
        model.pinned = UserDefaults.standard.bool(forKey: "benchmarkOpen")
        model.expanded = model.pinned
        setupPanel()
""", 1)
    # Argument-domain booleans arrive as strings on macOS. Install a typed
    # preference in each isolated bundle before constructing the model.
    marker = "        let delegate = AppDelegate(model: AppModel())"
    assert marker in source
    swift.write_text(source.replace(marker, """        precondition(Bundle.main.bundleIdentifier?.hasPrefix("dev.notchest.benchmark.") == true)
        let defaults = UserDefaults.standard
        defaults.set(defaults.bool(forKey: "benchmarkTracking"), forKey: "aiTracking")
        let model = AppModel()
        precondition(model.developer.trackingEnabled == defaults.bool(forKey: "benchmarkTracking"))
        let delegate = AppDelegate(model: model)"""))
    app = work/"Notchest.app"
    subprocess.run([str(work/"build.sh"), str(app)], check=True)
    return app


def run(work):
    app = build(work)
    directories = []
    stamp = datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z")
    for provider in ("Codex", "Claude Code"):
        folder = work/provider
        folder.mkdir()
        directories += ["-usageDirectory."+provider, str(folder)]
        for i in range(1, 1101):
            event = (dict(type="event_msg", payload=dict(type="token_count", info=dict(
                total_token_usage=dict(input_tokens=i, output_tokens=1)))) if provider == "Codex" else
                dict(type="assistant", message=dict(id=str(i), usage=dict(input_tokens=i, output_tokens=1))))
            (folder/f"{i}.jsonl").write_text(json.dumps(dict(timestamp=stamp, **event))+"\n")
    processes = {}
    try:
        for mode in ("collapsed", "open", "tracking"):
            path = work/(mode+".app")
            shutil.copytree(app, path)
            plist = path/"Contents/Info.plist"
            info = plistlib.loads(plist.read_bytes())
            info["CFBundleIdentifier"] = "dev.notchest.benchmark."+str(uuid.uuid4())
            plist.write_bytes(plistlib.dumps(info))
            subprocess.run(["codesign","--force","-s","-",str(path)],check=True)
            processes[mode] = subprocess.Popen([str(path/"Contents/MacOS/Notchest"),
                "-ApplePersistenceIgnoreState","YES","-setupCompleted.v1","YES","-hoverEnabled","NO",
                "-clipboardEnabled","NO","-automaticUpdateChecks","NO","-aiLiveAutoRefresh","NO",
                "-watchProjectActions","NO","-benchmarkTracking","YES" if mode=="tracking" else "NO",
                "-benchmarkOpen","YES" if mode=="open" else "NO",*directories])
        time.sleep(10)
        for index in range(args.windows):
            started = time.monotonic()
            first = {name:sample(p) for name,p in processes.items()}
            peak = {name:row.rss for name,row in first.items()}
            for second in range(1, args.seconds+1):
                time.sleep(max(0, started + second - time.monotonic()))
                last = {name:sample(p) for name,p in processes.items()}
                for name,row in last.items():
                    peak[name] = max(peak[name], row.rss)
            elapsed = time.monotonic()-started
            for name,row in last.items():
                base = first[name]
                print(json.dumps(dict(mode=name, version=info["CFBundleShortVersionString"], window=index+1,
                    seconds=round(elapsed,2), peakMiB=round(peak[name]/1048576,2),
                    cpu=round((row.user+row.system-base.user-base.system)*100*seconds_per_tick/elapsed,3),
                    interrupts=row.interrupt-base.interrupt)), flush=True)
    finally:
        for p in processes.values():
            if p.poll() is None:
                p.terminate()
        for p in processes.values():
            p.wait(timeout=10)


(root/".build").mkdir(exist_ok=True)
with tempfile.TemporaryDirectory(dir=root/".build") as temp:
    run(Path(temp))
