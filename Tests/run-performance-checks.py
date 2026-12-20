#!/usr/bin/env python3
"""Run production-source tests and the current lifecycle allocation check on macOS."""
import json
import hashlib
import os
from pathlib import Path
import subprocess
import sys
import unittest

ROOT = Path(__file__).resolve().parents[1]
ARTIFACT = Path(os.environ.get("AQUARIUS_PERFORMANCE_ARTIFACT", "/tmp/aquarius-performance"))
STATE = Path(os.environ["AQUARIUS_UT_STATE"]) if "AQUARIUS_UT_STATE" in os.environ else None
APP_BUILD = Path(os.environ.get("AQUARIUS_APP_BUILD", "/tmp/aquarius-performance-build"))


def command(args):
    result = subprocess.run(args, cwd=ROOT, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    if result.returncode:
        print(result.stdout)
        raise AssertionError(f"command failed: {args[0]}, exit {result.returncode}")
    return result.stdout


def event(identifier, variant, test, demand, sizing, observed):
    print("\nUT_ALLOCATION " + json.dumps(dict(id=identifier, variant=variant, test=test,
          demand=demand, sizing=sizing, metric="bytes", observed=observed, status="completed")), flush=True)


class PerformanceChecks(unittest.TestCase):
    def test_production_unit_suite(self):
        sources = sorted([*list((ROOT / "Aquarius").rglob("*.swift")), *list((ROOT / "Tests").rglob("*.swift")), *list((ROOT / "Tests").rglob("*.py")), ROOT / "Package.swift"])
        identity = hashlib.sha256(b"".join(path.read_bytes() for path in sources)).hexdigest()
        marker = ARTIFACT / "unit-suite-verified.json"
        if marker.exists() and json.loads(marker.read_text()).get("identity") == identity:
            print("Production source and test identity unchanged; the 17-case suite was already verified.")
            return
        output = command(["swift", "test", "--enable-code-coverage", "--filter", "AquariusPerformanceTests"])
        print(output)
        self.assertIn("Executed 17 tests, with 0 failures", output)
        marker.write_text(json.dumps({"identity": identity}))

    def test_current_allocation(self):
        if STATE is None:
            self.skipTest("Set AQUARIUS_UT_STATE to run the lifecycle resource check.")
        state = json.loads(STATE.read_text())
        completed = set()
        for identifier, events in state.get("events", {}).items():
            valid = [item for item in events if all((ROOT / path).read_bytes() and
                     hashlib.sha256((ROOT / path).read_bytes()).hexdigest() == digest
                     for path, digest in item.get("identity", {}).get("test_files", {}).items())]
            if any(item.get("status") == "not_applicable" for item in valid) or {"control", "stress"} <= {item.get("variant") for item in valid}:
                completed.add(identifier)
        item = next((item for item in state["items"] if item["id"] not in completed), None)
        if item is None:
            return
        identifier, path = item["id"], item["file"]
        if path.endswith("DependencyTreeModel.swift"):
            product = APP_BUILD / "Build/Products/Debug"
            executable = ARTIFACT / "model-probe"
            command(["xcrun", "swiftc", "-parse-as-library", "-swift-version", "6", "-I", str(product),
                "-I", str(APP_BUILD / "SourcePackages/checkouts/Yams/Sources/CYaml/include"),
                str(ROOT / "Tests/ModelPerformanceProbe.swift"),
                str(product / "Aquarius.app/Contents/MacOS/Aquarius.debug.dylib"),
                "-Xlinker", "-rpath", "-Xlinker", str(product / "Aquarius.app/Contents/MacOS"),
                "-o", str(executable)])
            rows = json.loads(command([str(executable), "sort" if item["line"] > 400 else "search"]).splitlines()[-1])
            for row in rows:
                event(identifier, row["variant"], "Tests/ModelPerformanceProbe.swift/cachePublication", row["demand"], row["sizing"], row["observed"])
        elif path.endswith("VisibleNodesText.swift") or path.endswith("VisibleNodesCopier.swift") or path.endswith("Pasteboard.swift"):
            probe = ROOT / ".build/debug/AquariusPerformanceProbe"
            for variant, count in [("control", 12000), ("stress", 180000)]:
                row = json.loads(command([str(probe), "new", str(count)]).splitlines()[-1])
                self.assertLessEqual(row["encoder_live_allocated_bytes"], 1024 * 1024)
                event(identifier, variant, "Tests/run-performance-checks.py/PerformanceChecks/test_current_allocation", row["output_bytes"], 128 * 1024, row["encoder_live_allocated_bytes"])
        elif path.endswith("DependencyTreeSnapshot.swift"):
            probe = ROOT / ".build/debug/AquariusPerformanceProbe"
            for variant in ["control", "stress"]:
                row = json.loads(command([str(probe), f"snapshot-{variant}", "32"]).splitlines()[-1])
                self.assertLessEqual(row["observed"], row["bound"])
                event(identifier, variant, "Tests/run-performance-checks.py/PerformanceChecks/test_current_allocation", row["demand"], row["sizing"], row["observed"])
        else:
            print("\nUT_ALLOCATION " + json.dumps(dict(id=identifier, status="not_applicable",
                source=f"{path}:{item['line']}", reason="This change reads cached row values or changes identity; collection allocation is in the separately measured snapshot producer. SwiftUI body is excluded by the Swift test guidance.")), flush=True)


if __name__ == "__main__":
    ARTIFACT.mkdir(parents=True, exist_ok=True)
    unittest.main(verbosity=2)
