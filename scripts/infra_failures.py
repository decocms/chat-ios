#!/usr/bin/env python3
"""Which failed UI tests may run a second time in CI: only those the simulator failed, never the app.

The rule: if our code could have caused it, it stays red. So a failed assertion, "Timed out while evaluating UI
query" (an app whose main thread is busy looks the same), a crash, "Lost connection to the application" and a hang
anywhere after the launch are all real failures. What's left:

- "Failed to get launch progress": the simulator never said whether the app had started;
- the time allowance ran out with the test still at launching (or ending) the app;
- Apple's test daemon, or the session between it and the test runner, was lost.

A test with any other failure beside one of these stays red, and so does every unit test (they run inside the app).

  scripts/infra_failures.py RESULT.xcresult   # prints what it would do with each failed test
"""
import json
import re
import subprocess
import sys

LAUNCH_PROGRESS = re.compile(r"Failed to get launch progress for ")
OUT_OF_TIME = re.compile(r"exceeded execution time allowance of ")
LOST_SESSION = re.compile(
    r"Lost connection to testmanagerd"
    r"|lost connection to (the test )?daemon"
    r"|Failed to establish communication with the test runner"
    r"|The test runner hung before establishing connection"
    r"|(The test runner failed|Failed) to initialize for UI testing"
)
# The app under test takes no part in these two steps yet. "Setting up automation session" and "Wait for … to idle"
# come next and need its main thread, so a hang there is not excused.
AT_LAUNCH = re.compile(r"(Launch|Terminate) \S+$")


def cases(results):
    """Every test in `xcresulttool get test-results tests`: id for -only-testing, result, failure messages."""
    found = []

    def messages(node):
        own = [node["name"]] if node.get("nodeType") == "Failure Message" else []
        return own + [m for child in node.get("children", []) for m in messages(child)]

    def walk(node, bundle, ui):
        kind = node.get("nodeType", "")
        if kind.endswith("test bundle"):
            bundle, ui = node["name"], kind.startswith("UI")
        if kind == "Test Case":
            case = node["nodeIdentifier"]
            found.append({"id": bundle + "/" + re.sub(r"\(\)$", "", case), "case": case, "ui": ui,
                          "result": node.get("result"), "messages": messages(node)})
            return
        for child in node.get("children", []):
            walk(child, bundle, ui)

    for node in results.get("testNodes", []):
        walk(node, None, False)
    return found


def hung_step(activities):
    """The step a test ran out of time in: xcodebuild notes the overrun inside it (`… test-results activities`)."""

    def find(steps, inside):
        for step in steps or []:
            if OUT_OF_TIME.search(step.get("title", "")):
                return inside
            found = find(step.get("childActivities"), step.get("title", ""))
            if found:
                return found
        return None

    runs = activities.get("testRuns") or [{}]
    return find(runs[-1].get("activities"), None)


def excuse(case, activities_of):
    """Why this failed test may run again, or None when it stays red. `activities_of(case)` is asked only if needed."""
    if not case["ui"] or not case["messages"]:
        return None
    reasons = []
    for message in case["messages"]:
        if LAUNCH_PROGRESS.search(message):
            reasons.append("the simulator never reported the app's launch")
        elif LOST_SESSION.search(message):
            reasons.append("the test session was lost")
        elif OUT_OF_TIME.search(message):
            step = hung_step(activities_of(case["case"])) or ""
            if not AT_LAUNCH.search(step):
                return None
            reasons.append('hung at "%s"' % step)
        else:
            return None
    return "; ".join(dict.fromkeys(reasons))


def sort_failures(results, activities_of):
    """(run again: [(case, why)], stay red: [case])"""
    again, red = [], []
    for case in cases(results):
        if case["result"] != "Failed":
            continue
        why = excuse(case, activities_of)
        if why:
            again.append((case, why))
        else:
            red.append(case)
    return again, red


def xcresult(kind, bundle, *more):
    out = subprocess.run(["xcrun", "xcresulttool", "get", "test-results", kind, "--path", str(bundle), *more],
                         check=True, stdout=subprocess.PIPE, timeout=300).stdout
    return json.loads(out)


def read(bundle):
    """(results, activities_of) of a result bundle on disk."""
    return xcresult("tests", bundle), lambda case: xcresult("activities", bundle, "--test-id", case)


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    again, red = sort_failures(*read(sys.argv[1]))
    for case, why in again:
        print("run again  %s: %s" % (case["id"], why))
    for case in red:
        print("stays red  %s: %s" % (case["id"], " | ".join(case["messages"])[:300]))
