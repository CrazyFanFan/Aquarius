"""Run graph, path and native canvas checks against the built macOS Debug module."""
import json
import pathlib
import subprocess
import sys

root = pathlib.Path(__file__).resolve().parent.parent
derived_data = pathlib.Path(sys.argv[1]).resolve()
fixture = pathlib.Path(sys.argv[2]).resolve() if len(sys.argv) > 2 and sys.argv[2] != '-' else None
env_file = pathlib.Path(sys.argv[3]).resolve() if len(sys.argv) > 3 else None
product = derived_data / 'Build/Products/Debug'
executable = derived_data / 'dependency-paths-model-probe'

subprocess.run(['swift', 'test', '--filter',
                'DependencyGraphTests|DependencyPathSearchTests|TreePresentationTests|VisibleNodesTextTests|VisibleNodesCopierTests'],
               cwd=root, check=True)
subprocess.run(['xcrun', 'swiftc', '-parse-as-library', '-swift-version', '6', '-I', str(product),
                '-I', str(derived_data / 'SourcePackages/checkouts/Yams/Sources/CYaml/include'),
                str(root / 'Tests/DependencyPathsModelProbe.swift'),
                str(product / 'Aquarius.app/Contents/MacOS/Aquarius.debug.dylib'),
                '-Xlinker', '-rpath', '-Xlinker', str(product / 'Aquarius.app/Contents/MacOS'),
                '-o', str(executable)], cwd=root, check=True)
fixture_args = [str(fixture)] if fixture else []
subprocess.run([str(executable), 'all', *fixture_args], cwd=root, check=True)
if env_file:
    # Scope metadata belongs to the test skill; use its positions only to bind resource evidence.
    items = json.loads((env_file.parent / '.lifecycle/allocation.json').read_text())['items']
    for item in items:
        if item['file'].endswith(('DependencyPathsView.swift', 'DependencyGraphView.swift')):
            print('UT_ALLOCATION ' + json.dumps({
                'id': item['id'], 'status': 'not_applicable',
                'source': f"{item['file']}:{item['line']}",
                'reason': 'SwiftUI body composition is excluded from algorithm tests; native canvas events and graph storage are tested separately.'
            }), flush=True)
        else:
            subprocess.run([str(executable), item['id'], *fixture_args], cwd=root, check=True)
