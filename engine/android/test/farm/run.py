#!/usr/bin/env python3
"""Runs the app and test of package.sh on real Android phones of AWS Device Farm.

    run.py <folder with app.apk, test.zip and spec.yml> <output folder> <model> [<model>...]
    run.py --devices

Only our own test game goes there, never somebody else's game (Nello, 26/12).
It never spends money: a run starts only if, after its longest possible
length, KEEP of the free minutes would still be left.
"""
import json, os, subprocess, sys, time, urllib.request

KEEP = 100     # of the 1,000 free minutes
LONGEST = 12   # minutes for each phone, then the farm stops the test


def farm(command, **options):
    args = ["aws", "devicefarm", command, "--region", "us-west-2", "--output", "json"]
    for name, value in options.items():
        args += ["--" + name.replace("_", "-"), value if isinstance(value, str) else json.dumps(value)]
    out = subprocess.run(args, check=True, capture_output=True, text=True).stdout
    return json.loads(out) if out.strip() else {}


def devices():
    found = farm("list-devices", filters=[{"attribute": "PLATFORM", "operator": "EQUALS", "values": ["ANDROID"]},
                                          {"attribute": "FLEET_TYPE", "operator": "EQUALS", "values": ["PUBLIC"]}])
    return [d for d in found["devices"] if d.get("availability") != "TEMPORARY_NOT_AVAILABLE"]


def free_minutes():
    account = farm("get-account-settings")["accountSettings"]
    return account.get("trialMinutes", {}).get("remaining", 0)


def upload(project, path, kind):
    made = farm("create-upload", project_arn=project, name=os.path.basename(path), type=kind)["upload"]
    with open(path, "rb") as f:
        body = f.read()
    urllib.request.urlopen(urllib.request.Request(made["url"], data=body, method="PUT",
                                                  headers={"Content-Type": "application/octet-stream"}))
    while True:
        now = farm("get-upload", arn=made["arn"])["upload"]
        if now["status"] == "SUCCEEDED":
            return made["arn"]
        if now["status"] == "FAILED":
            sys.exit(f"::error::{path} refused: {now.get('message')} {now.get('metadata')}")
        time.sleep(5)


def main():
    if sys.argv[1] == "--devices":
        print("free minutes left:", free_minutes())
        for d in sorted(devices(), key=lambda d: (d["name"], d["os"])):
            print(f'{d["name"]} | Android {d["os"]} | {d.get("availability")}')
        return
    folder, out, models = sys.argv[1], sys.argv[2], sys.argv[3:]
    os.makedirs(out, exist_ok=True)
    chosen = []
    found = devices()
    print("the farm has:", "; ".join(sorted({d["name"] for d in found})))
    order = ["HIGHLY_AVAILABLE", "AVAILABLE", "BUSY"]
    for model in models:
        # The first of the line's models that the farm has: "A36 5G|A35".
        same = next((s for s in ([d for d in found if d["name"].lower().endswith(m.strip().lower())]
                                 for m in model.split("|")) if s), None)
        if not same:
            sys.exit(f"::error::no {model} on the farm")
        chosen.append(min(same, key=lambda d: order.index(d["availability"]) if d.get("availability") in order else 9))
        print("chosen:", chosen[-1]["name"], chosen[-1]["os"])
    project = next(p["arn"] for p in farm("list-projects")["projects"] if p["name"] == "retrodex")
    left, needed = free_minutes(), LONGEST * len(chosen) + KEEP
    print(f"free minutes left: {left}, needed: {needed}")
    if left < needed:
        sys.exit("::error::not enough free minutes: nothing was started")
    app = upload(project, os.path.join(folder, "app.apk"), "ANDROID_APP")
    test = upload(project, os.path.join(folder, "test.zip"), "APPIUM_PYTHON_TEST_PACKAGE")
    spec = upload(project, os.path.join(folder, "spec.yml"), "APPIUM_PYTHON_TEST_SPEC")
    run = farm("schedule-run", project_arn=project, app_arn=app, name="pages",
               device_selection_configuration={"filters": [{"attribute": "ARN", "operator": "IN",
                                                            "values": [d["arn"] for d in chosen]}],
                                               "maxDevices": len(chosen)},
               test={"type": "APPIUM_PYTHON", "testPackageArn": test, "testSpecArn": spec},
               configuration={"billingMethod": "METERED"},
               execution_configuration={"jobTimeoutMinutes": LONGEST, "videoCapture": True})["run"]
    # Even if a phone never gets free: no run is left waiting.
    limit = time.time() + 60 * 60
    while run["status"] != "COMPLETED":
        if time.time() > limit:
            farm("stop-run", arn=run["arn"])
            sys.exit("::error::the farm took more than an hour: stopped")
        time.sleep(20)
        run = farm("get-run", arn=run["arn"])["run"]
    print("result:", run["result"], run.get("message", ""), run.get("deviceMinutes"))
    failed = run["result"] != "PASSED"
    for job in farm("list-jobs", arn=run["arn"])["jobs"]:
        device = f'{job["device"]["name"]} Android {job["device"]["os"]}'
        print(f'=== {device}: {job["result"]} {job.get("message", "")}')
        lines = []
        for kind in ("FILE", "LOG", "SCREENSHOT"):
            for a in farm("list-artifacts", arn=job["arn"], type=kind)["artifacts"]:
                file = os.path.join(out, f'{device}-{a["name"]}'.replace("/", "_").replace(" ", "_") + "." + a["extension"])
                while os.path.exists(file):
                    file += "x"
                urllib.request.urlretrieve(a["url"], file)
                if kind != "SCREENSHOT" and a["extension"] not in ("mp4", "zip"):
                    with open(file, errors="replace") as f:
                        for line in f:
                            for mark in ("[pages]",):
                                if mark in line:
                                    lines.append(line[line.index(mark):].strip())
        print("\n".join(dict.fromkeys(lines)) or "no lines in the log")
        failed = failed or not lines
    print("free minutes left:", free_minutes())
    sys.exit(1 if failed else 0)


main()
