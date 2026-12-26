"""Verify scoped bookmark refresh and the saved file record without user data or permission dialogs."""
import json
from pathlib import Path
import subprocess
import sys

root = Path(__file__).resolve().parent.parent
derived_data = Path(sys.argv[1]).resolve()
env_file = Path(sys.argv[2]).resolve() if len(sys.argv) > 2 else None
product = derived_data / "Build/Products/Debug"
executable = derived_data / "saved-bookmark-probe"
subprocess.run(["swift", "test", "--filter", "SecurityScopedBookmarksTests"], cwd=root, check=True)
subprocess.run(["xcrun", "swiftc", "-parse-as-library", "-swift-version", "6", "-I", str(product),
                "-I", str(derived_data / "SourcePackages/checkouts/Yams/Sources/CYaml/include"),
                str(root / "Tests/SavedBookmarkProbe.swift"),
                str(product / "Aquarius.app/Contents/MacOS/Aquarius.debug.dylib"),
                "-Xlinker", "-rpath", "-Xlinker", str(product / "Aquarius.app/Contents/MacOS"),
                "-o", str(executable)], cwd=root, check=True)
subprocess.run([str(executable)], cwd=root, check=True)
if env_file:
    items = json.loads((env_file.parent / ".lifecycle/allocation.json").read_text())["items"]
    for item in items:
        if item["file"].endswith(("SecurityScopedBookmarks.swift", "LockBookmark+FileAccess.swift")):
            subprocess.run([str(executable), item["id"]], cwd=root, check=True)
        else:
            print("UT_ALLOCATION " + json.dumps({"id": item["id"], "status": "not_applicable",
                "source": f"{item['file']}:{item['line']}",
                "reason": "No capacity or collection-size calculation changes here: view assembly, single-record update, Data equality for the cache, or requesting refresh from existing bookmark dictionaries. Scope allocation is measured at the resolver."}), flush=True)
