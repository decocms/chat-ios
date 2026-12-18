#!/usr/bin/env python3
"""`make ci-test`: the whole suite once, with limits; then one second chance for what the simulator failed.

On the runner image 20261207.648 the whole simulator stops for minutes, at times over an hour (in run 50002639358, on
main, every process in it and the host's CoreSimulator log went silent together for 10 minutes). One such stall used
to eat the run. Here it costs minutes:

- each test has ALLOWANCE seconds; xcodebuild then fails it, restarts the runner and goes on with the rest;
- if the build stalls (BUILD seconds without finishing, no error) or no test starts within FIRST_TEST seconds, the
  simulator is rebooted and that step started over: once per run. A build that ends in errors is red at once;
- the failures that scripts/infra_failures.py blames on the simulator run again, once. Any other failure is final.

Green = every test passed, in the first pass or, for those few, in the second. Both result bundles stay in .build/ci.

CI_SHARD=k/n (ci.yml runs n jobs) runs only every nth test of the sorted list, from the kth: n runners share the suite,
so each pass is a third of the hour, and a stall on one runner's host costs that shard, not the whole suite.
"""
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import time
from pathlib import Path

import infra_failures

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / ".build" / "ci"
# Twice the slowest healthy test on the runner (170-230 s). xcodebuild rounds up to whole minutes.
ALLOWANCE = int(os.environ.get("CI_TEST_ALLOWANCE", 480))
# A slow run that finished needed up to 8 minutes to reach its first test. A stalled one (50088400890) sat for 86.
FIRST_TEST = 15 * 60
# The tests' build took 7.5 minutes on the runner (50151598151); a stalled one sat in SwiftTerm's first compile step.
# Healthy passes take 53-75 minutes. TOTAL covers the build and both passes, and stays under the step's 120 (ci.yml).
PASS_1, PASS_2, BUILD, TOTAL = 85 * 60, 20 * 60, 15 * 60, 115 * 60
STARTED = re.compile(r"^Test Case '.*' started")
WORTH_PRINTING = re.compile(r"^Test Case '-\[DecoUITests.*(passed|failed|skipped)|error: |Restarting after|^\*\* ")


def say(text):
    print(time.strftime("%H:%M:%S ") + text, flush=True)


def stop(process):
    """SIGINT first: xcodebuild then closes its result bundle, so what ran can still be read."""
    for sig, wait in ((signal.SIGINT, 120), (signal.SIGKILL, 30)):
        process.send_signal(sig)
        try:
            return process.wait(wait)
        except subprocess.TimeoutExpired:
            say("TIMEOUT: xcodebuild (pid %d) ignored %s for %d s" % (process.pid, sig.name, wait))


def xcodebuild(action, udid, *more):
    return ["xcodebuild", action, "-skipPackagePluginValidation", "-project", "Deco.xcodeproj", "-scheme", "Deco",
            "-destination", "id=" + udid, "-derivedDataPath", str(ROOT / ".build" / "DerivedData"), *more]


def watch(command, log, limit, first_test=None):
    """Runs it with its output in `log`. Returns its exit code, "cut" (over the limit) or "no test started"."""
    began = time.monotonic()
    with open(log, "wb") as sink:
        process = subprocess.Popen(command, cwd=ROOT, stdout=sink, stderr=subprocess.STDOUT)
    started, rest = first_test is None, ""
    try:
        with open(log, encoding="utf-8", errors="replace") as source:
            while True:
                code = process.poll()
                lines = (rest + source.read()).split("\n")
                rest = lines.pop()
                for line in lines:
                    started = started or bool(STARTED.search(line))
                    if WORTH_PRINTING.search(line):
                        say(line[:400])
                if code is not None:
                    return code
                spent = time.monotonic() - began
                if spent > limit:
                    say("TIMEOUT: over the %d min limit, stopping" % (limit // 60))
                    stop(process)
                    return "cut"
                if not started and spent > first_test:
                    say("TIMEOUT: no test started in %d min, stopping" % (first_test // 60))
                    stop(process)
                    return "no test started"
                time.sleep(1)
    finally:
        if process.poll() is None:
            stop(process)


def boot(restart=False):
    """The pinned simulator, booted (scripts/sim.sh). One try more if it doesn't answer in time."""
    for attempt in (1, 2):
        try:
            if restart or attempt == 2:
                udid = (ROOT / ".simulator").read_text().strip()
                subprocess.run(["xcrun", "simctl", "shutdown", udid], timeout=120)
            return subprocess.run([str(ROOT / "scripts" / "sim.sh")], cwd=ROOT, check=True, stdout=subprocess.PIPE,
                                  timeout=300).stdout.decode().strip()
        except subprocess.TimeoutExpired:
            say("TIMEOUT: the simulator didn't boot (try %d of 2)" % attempt)
    sys.exit("The simulator doesn't boot: no test ran.")


def run_tests(udid, name, limit, only=()):
    bundle = OUT / (name + ".xcresult")
    code = watch(xcodebuild("test-without-building", udid, "-parallel-testing-enabled", "NO",
                            "-test-timeouts-enabled", "YES",
                            "-default-test-execution-time-allowance", str(ALLOWANCE),
                            "-maximum-test-execution-time-allowance", str(ALLOWANCE),
                            "-resultBundlePath", str(bundle), *("-only-testing:" + test for test in only)),
                 OUT / (name + ".log"), limit, FIRST_TEST)
    return code, bundle


def expected(udid, only=()):
    """Every test the scheme has, so a test that never ran can't hide behind a green second pass."""
    path = OUT / "tests.json"
    subprocess.run(xcodebuild("test-without-building", udid, "-enumerate-tests", "-test-enumeration-style", "flat",
                              "-test-enumeration-format", "json", "-test-enumeration-output-path", str(path),
                              *("-only-testing:" + test for test in only)),
                   cwd=ROOT, check=True, stdout=subprocess.DEVNULL, timeout=600)
    return enumerated(json.loads(path.read_text()))


def enumerated(listing):
    return {re.sub(r"\(\)$", "", test["identifier"]) for value in listing["values"] for test in value["enabledTests"]}


def missing(listed, *passes):
    """The listed tests that no pass has a passed (or, as the suite itself decides, skipped) result for."""
    done = {case["id"] for results in passes for case in infra_failures.cases(results)
            if case["result"] in ("Passed", "Skipped", "Expected Failure")}
    return sorted(listed - done)


def shard(listed, spec):
    """CI_SHARD=k/n, k from 1: the kth of n shares of the suite. Together the n shares are every test, each once."""
    k, n = (int(part) for part in spec.split("/"))
    if not 1 <= k <= n:
        sys.exit("CI_SHARD=%s: want k/n with 1 <= k <= n" % spec)
    share = sorted(listed)[k - 1::n]
    if not share:
        sys.exit("CI_SHARD=%s: no test falls in this shard" % spec)
    return share


def tell(lines):
    """The log, and the run's summary page on GitHub."""
    for line in lines:
        say(line)
    if os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as page:
            page.write("\n".join("- " + line for line in lines) + "\n")


def main(only):
    end = time.monotonic() + TOTAL
    shutil.rmtree(OUT, ignore_errors=True)
    OUT.mkdir(parents=True)
    udid, rebooted = boot(), False
    code = watch(xcodebuild("build-for-testing", udid), OUT / "build.log", BUILD)
    if code == "cut":
        tell(["The build stalled for %d min with no error: the simulator was rebooted and the build started over."
              % (BUILD // 60)])
        udid, rebooted = boot(restart=True), True
        code = watch(xcodebuild("build-for-testing", udid), OUT / "build-after-reboot.log", BUILD)
    if code != 0:
        return "The tests don't build." if isinstance(code, int) else "The build stalled again (%s)." % code
    if os.environ.get("CI_SHARD") and not only:
        only = shard(expected(udid), os.environ["CI_SHARD"])
        tell(["Shard %s: %d tests, %s to %s." % (os.environ["CI_SHARD"], len(only), only[0], only[-1])])

    code, bundle = run_tests(udid, "pass-1", min(PASS_1, end - time.monotonic()), only)
    if code == "no test started" and not rebooted:
        tell(["No test started in %d min: the simulator was rebooted and the suite started over." % (FIRST_TEST // 60)])
        udid = boot(restart=True)
        code, bundle = run_tests(udid, "pass-1-after-reboot", min(PASS_1, end - time.monotonic()), only)
    if code == 0:
        return None
    if not isinstance(code, int):
        return "The first pass didn't finish (%s)." % code

    results, activities_of = infra_failures.read(bundle)
    again, red = infra_failures.sort_failures(results, activities_of)
    tell(["FAILED, stays red: %s: %s" % (case["id"], " | ".join(case["messages"])[:300]) for case in red])
    if not again:
        return "%d failed." % len(red) if red else "xcodebuild failed (%s) with no failed test: see .build/ci." % code

    if os.environ.get("GITHUB_OUTPUT"):
        with open(os.environ["GITHUB_OUTPUT"], "a") as output:
            output.write("second_pass=true\n")
    tell(["RUNS TWICE: %s: %s" % (case["id"], why) for case, why in again])
    code, bundle = run_tests(udid, "pass-2", max(60, min(PASS_2, end - time.monotonic())),
                             [case["id"] for case, _ in again])
    if code != 0:
        return "The second pass failed too (%s)." % code
    if red:
        return "%d failed in the first pass." % len(red)
    lost = missing(expected(udid, only), results, infra_failures.read(bundle)[0])
    if lost:
        return "Never passed, or never ran: " + ", ".join(lost)
    tell(["Green with a second pass for %d test(s), named above." % len(again)])
    return None


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
