"""python3 scripts/test_ci.py: the rule for the second pass (infra_failures.py) and the pass itself (ci_test.py)."""
import json
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import ci_test
import infra_failures

# Messages as Xcode writes them; the first two are from runs 50118571965 and 50061080015, OVERRUN from a local run.
LAUNCH = ("testAgentsPane(): Failed to get launch progress for <XCUIApplicationImpl: 0x10 cx.deco.ios>: "
          "Timed out while requesting launch progress.")
QUERY = "Failed to get matching snapshot: Timed out while evaluating UI query."
OVERRUN = "Test exceeded execution time allowance of 6 minutes"
DAEMON = "Lost connection to testmanagerd"
ASSERTION = 'XCTAssertEqual failed: ("2") is not equal to ("1")'


def case(name, result="Failed", *messages):
    return {"nodeType": "Test Case", "name": name + "()", "nodeIdentifier": "DecoUITests/%s()" % name,
            "result": result, "children": [{"nodeType": "Failure Message", "name": text} for text in messages]}


def results(*ui, unit=()):
    return {"testNodes": [{"nodeType": "Test Plan", "name": "Deco", "children": [
        {"nodeType": "Unit test bundle", "name": "DecoTests", "children": list(unit)},
        {"nodeType": "UI test bundle", "name": "DecoUITests", "children": [
            {"nodeType": "Test Suite", "name": "DecoUITests", "children": list(ui)}]}]}]}


def stuck_at(*path):
    """Activities of a test that ran out of time inside `path` (outermost step first), shaped as in a real bundle."""
    step = {"title": OVERRUN, "childActivities": [{"title": "2026-12-17 20:23:07 +0000-Spindump.txt"}]}
    for title in reversed(path):
        step = {"title": title, "childActivities": [step]}
    return lambda _: {"testRuns": [{"activities": [{"title": "Set Up"}, step, {"title": "Tear Down"}]}]}


def never(_):
    raise AssertionError("activities read without need")


def again(*messages, activities=never, unit=False):
    one = case("testAgentsPane", "Failed", *messages)
    found, red = infra_failures.sort_failures(results(unit=[one]) if unit else results(one), activities)
    assert len(found) + len(red) == 1
    return bool(found)


class Rule(unittest.TestCase):
    def test_the_simulators_failures_run_again(self):
        self.assertTrue(again(LAUNCH))
        self.assertTrue(again(DAEMON))
        self.assertTrue(again(LAUNCH, DAEMON))

    def test_what_the_app_can_cause_stays_red(self):
        for message in (ASSERTION, QUERY, "Lost connection to the application (pid 42).", "Crash: Deco at main.swift",
                        "cx.deco.ios crashed", "Failed to launch cx.deco.ios", "a failure nobody has seen yet"):
            self.assertFalse(again(message), message)

    def test_one_real_failure_beside_the_simulators_keeps_the_test_red(self):
        self.assertFalse(again(LAUNCH, ASSERTION))
        self.assertFalse(again(QUERY, LAUNCH))
        self.assertFalse(again(OVERRUN, ASSERTION, activities=stuck_at("Launch cx.deco.ios")))

    def test_out_of_time_runs_again_only_at_the_launch(self):
        self.assertTrue(again(OVERRUN, activities=stuck_at("Open cx.deco.ios", "Launch cx.deco.ios")))
        self.assertTrue(again(OVERRUN, activities=stuck_at("Open cx.deco.ios", "Launch cx.deco.ios",
                                                           "Terminate cx.deco.ios:42")))
        for path in (("Tap Button", "Wait for cx.deco.ios to idle"), ("Find the Button",),
                     ("Open cx.deco.ios", "Launch cx.deco.ios", "Wait for cx.deco.ios to idle"),
                     ("Open cx.deco.ios", "Launch cx.deco.ios", "Setting up automation session")):
            self.assertFalse(again(OVERRUN, activities=stuck_at(*path)), path)
        self.assertFalse(again(OVERRUN, activities=lambda _: {}))

    def test_a_unit_test_or_a_failure_without_a_message_stays_red(self):
        self.assertFalse(again(LAUNCH, unit=True))
        self.assertFalse(again())

    def test_passed_and_skipped_tests_are_left_alone(self):
        found, red = infra_failures.sort_failures(results(case("testA", "Passed"), case("testB", "Skipped")), never)
        self.assertEqual((found, red), ([], []))


class Passes(unittest.TestCase):
    """ci_test.main with the simulator and xcodebuild replaced."""

    def run_main(self, first, second=None, listed=("testA", "testB"), codes=None, builds=(0,), shard=None):
        bundles = {"pass-1": first, "pass-1-after-reboot": first, "pass-2": second}
        codes, ran, builds = codes or {"pass-1": 65, "pass-2": 0}, [], list(builds)

        def boot(restart=False):
            ran.append(("reboot", [])) if restart else None
            return "SIM"

        def watch(command, log, limit, first_test=None):
            ran.append((Path(log).stem, []))
            return builds.pop(0)

        def run_tests(udid, name, limit, only=()):
            ran.append((name, list(only)))
            return codes[name], name

        with tempfile.TemporaryDirectory() as out, mock.patch.multiple(
                ci_test, OUT=Path(out) / "ci", boot=boot, watch=watch,
                run_tests=run_tests, say=lambda text: None,
                expected=lambda udid, only=(): set(only) or {"DecoUITests/DecoUITests/" + name for name in listed}), \
                mock.patch.object(infra_failures, "read", lambda bundle: (bundles[bundle], never)), \
                mock.patch.dict("os.environ", clear=False) as env:
            env.pop("GITHUB_STEP_SUMMARY", None), env.pop("GITHUB_OUTPUT", None), env.pop("CI_SHARD", None)
            if shard:
                env["CI_SHARD"] = shard
            return ci_test.main(()), [step for step in ran if step[0] != "build"]

    def test_a_green_first_pass_is_the_end(self):
        self.assertEqual(self.run_main(None, codes={"pass-1": 0}), (None, [("pass-1", [])]))

    def test_only_the_simulators_failure_runs_twice(self):
        error, ran = self.run_main(results(case("testA", "Failed", LAUNCH), case("testB", "Passed")),
                                   results(case("testA", "Passed")))
        self.assertIsNone(error)
        self.assertEqual(ran, [("pass-1", []), ("pass-2", ["DecoUITests/DecoUITests/testA"])])

    def test_an_assertion_never_runs_twice(self):
        error, ran = self.run_main(results(case("testA", "Failed", ASSERTION), case("testB", "Passed")))
        self.assertEqual((error, len(ran)), ("1 failed.", 1))

    def test_an_assertion_stays_red_beside_a_green_second_pass(self):
        error, ran = self.run_main(results(case("testA", "Failed", LAUNCH), case("testB", "Failed", ASSERTION)),
                                   results(case("testA", "Passed")))
        self.assertEqual(error, "1 failed in the first pass.")
        self.assertEqual(ran[1][1], ["DecoUITests/DecoUITests/testA"])

    def test_there_is_no_third_pass(self):
        error, ran = self.run_main(results(case("testA", "Failed", LAUNCH), case("testB", "Passed")),
                                   results(case("testA", "Failed", LAUNCH)), codes={"pass-1": 65, "pass-2": 65})
        self.assertEqual((error, len(ran)), ("The second pass failed too (65).", 2))

    def test_a_test_that_never_ran_is_red(self):
        error, _ = self.run_main(results(case("testA", "Failed", LAUNCH)), results(case("testA", "Passed")))
        self.assertEqual(error, "Never passed, or never ran: DecoUITests/DecoUITests/testB")

    def test_a_first_pass_cut_short_is_red(self):
        error, ran = self.run_main(None, codes={"pass-1": "cut"})
        self.assertEqual((error, len(ran)), ("The first pass didn't finish (cut).", 1))

    def test_no_test_started_gets_one_reboot(self):
        error, ran = self.run_main(None, codes={"pass-1": "no test started", "pass-1-after-reboot": 0})
        self.assertEqual((error, [name for name, _ in ran]), (None, ["pass-1", "reboot", "pass-1-after-reboot"]))
        error, ran = self.run_main(None, codes={"pass-1": "no test started",
                                                "pass-1-after-reboot": "no test started"})
        self.assertEqual((error, len(ran)), ("The first pass didn't finish (no test started).", 3))

    def test_a_build_with_errors_is_red_at_once(self):
        self.assertEqual(self.run_main(None, builds=(65,)), ("The tests don't build.", []))

    def test_a_stalled_build_gets_the_one_reboot(self):
        error, ran = self.run_main(None, codes={"pass-1": 0}, builds=("cut", 0))
        self.assertEqual((error, [name for name, _ in ran]), (None, ["reboot", "build-after-reboot", "pass-1"]))
        self.assertEqual(self.run_main(None, builds=("cut", 65))[0], "The tests don't build.")
        self.assertEqual(self.run_main(None, builds=("cut", "cut"))[0], "The build stalled again (cut).")

    def test_one_reboot_per_run(self):
        error, ran = self.run_main(None, codes={"pass-1": "no test started"}, builds=("cut", 0))
        self.assertEqual(error, "The first pass didn't finish (no test started).")
        self.assertEqual([name for name, _ in ran], ["reboot", "build-after-reboot", "pass-1"])


    def test_a_shard_runs_its_share_and_the_shares_cover_the_suite(self):
        listed = ("testE", "testA", "testD", "testB", "testC")
        shares = []
        for k in (1, 2, 3):
            error, ran = self.run_main(None, codes={"pass-1": 0}, listed=listed, shard="%d/3" % k)
            self.assertIsNone(error)
            self.assertEqual([name for name, _ in ran], ["pass-1"])
            shares.append(ran[0][1])
        self.assertEqual(shares[0], ["DecoUITests/DecoUITests/testA", "DecoUITests/DecoUITests/testD"])
        everything = sorted(test for share in shares for test in share)
        self.assertEqual(everything, sorted("DecoUITests/DecoUITests/" + name for name in listed))

    def test_a_shard_reruns_and_checks_only_its_share(self):
        error, ran = self.run_main(results(case("testA", "Failed", LAUNCH)), results(case("testA", "Passed")),
                                   listed=("testA", "testB"), shard="1/2")
        self.assertIsNone(error)
        self.assertEqual(ran, [("pass-1", ["DecoUITests/DecoUITests/testA"]),
                               ("pass-2", ["DecoUITests/DecoUITests/testA"])])

    def test_a_bad_shard_stops(self):
        for spec in ("0/3", "4/3", "3/2"):
            with self.assertRaises(SystemExit):
                ci_test.shard({"a", "b"}, spec)
        with self.assertRaises(SystemExit):
            ci_test.shard({"a"}, "2/2")


class Watch(unittest.TestCase):
    """The limits, on a real process."""

    def watch(self, script, limit, first_test=None):
        with tempfile.TemporaryDirectory() as out, mock.patch.object(ci_test, "say", lambda text: None):
            return ci_test.watch([sys.executable, "-u", "-c", script], Path(out) / "log", limit, first_test)

    def test_exit_code_and_limits(self):
        self.assertEqual(self.watch("raise SystemExit(65)", 30), 65)
        self.assertEqual(self.watch("import time; time.sleep(60)", 1), "cut")
        self.assertEqual(self.watch("import time; time.sleep(60)", 30, 1), "no test started")
        started = "import time; print(\"Test Case '-[A b]' started.\"); time.sleep(3)"
        self.assertEqual(self.watch(started, 30, 2), 0)


if __name__ == "__main__":
    unittest.main()
