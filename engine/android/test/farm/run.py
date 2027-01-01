#!/usr/bin/env python3
"""Runs the packages of package.sh on real iPhones of AWS Device Farm.

    run.py <folder with app.ipa and test.ipa> <output folder> <model> [<model>...]
    run.py --devices

Only our own test game goes there, never somebody else's game (Nello, 26/12).
It never spends money: a run starts only if, after its longest possible
length, KEEP of the free minutes would still be left.
"""
import json, os, subprocess, sys, time, urllib.request

KEEP = 100     # of the 1,000 free minutes
LONGEST = 12   # minutes for each iPhone, then the farm stops the test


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
    for model in models:
        same = [d for d in devices() if d["name"].lower() in (model.lower(), "apple " + model.lower())]
        if not same:
            sys.exit(f"::error::no {model} on the farm")
        order = ["HIGHLY_AVAILABLE", "AVAILABLE", "BUSY"]
        chosen.append(min(same, key=lambda d: order.index(d["availability"]) if d.get("availability") in order else 9))
    project = next(p["arn"] for p in farm("list-projects")["projects"] if p["name"] == "retrodex")
    left, needed = free_minutes(), LONGEST * len(chosen) + KEEP
    print(f"free minutes left: {left}, needed: {needed}")
    if left < needed:
        sys.exit("::error::not enough free minutes: nothing was started")
    app = upload(project, os.path.join(folder, "app.ipa"), "IOS_APP")
    test = upload(project, os.path.join(folder, "test.ipa"), "XCTEST_UI_TEST_PACKAGE")
    run = farm("schedule-run", project_arn=project, app_arn=app, name="speed",
               device_selection_configuration={"filters": [{"attribute": "ARN", "operator": "IN",
                                                            "values": [d["arn"] for d in chosen]}],
                                               "maxDevices": len(chosen)},
               test={"type": "XCTEST_UI", "testPackageArn": test},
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
        device = f'{job["device"]["name"]} iOS {job["device"]["os"]}'
        print(f'=== {device}: {job["result"]} {job.get("message", "")}')
        speeds = []
        for kind in ("FILE", "LOG", "SCREENSHOT"):
            for a in farm("list-artifacts", arn=job["arn"], type=kind)["artifacts"]:
                file = os.path.join(out, f'{device}-{a["name"]}'.replace("/", "_").replace(" ", "_") + "." + a["extension"])
                while os.path.exists(file):
                    file += "x"
                urllib.request.urlretrieve(a["url"], file)
                if kind != "SCREENSHOT" and a["extension"] not in ("mp4", "zip"):
                    with open(file, errors="replace") as f:
                        for line in f:
                            # Also how the engine says it copies pictures on this iPhone.
                            for mark in ("[stress]", "[Retrodex] picture copies"):
                                if mark in line:
                                    speeds.append(line[line.index(mark):].strip())
        print("\n".join(dict.fromkeys(speeds)) or "no speeds in the log")
        failed = failed or not speeds
    print("free minutes left:", free_minutes())
    sys.exit(1 if failed else 0)


main()
