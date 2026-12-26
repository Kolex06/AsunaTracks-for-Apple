#!/usr/bin/env python3
"""Run native model/API/action regression tests without live mutations or widget cache writes."""
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path
import subprocess
import tempfile
import sys

root = Path(__file__).resolve().parent.parent
base = ['AsunaTracks/Shared/Models.swift', 'AsunaTracks/Shared/SiteModels.swift',
        'AsunaTracks/Shared/ProgressSnapshot.swift', 'AsunaTracks/iOS/APIClient.swift']
publisher = 'Tests/Support/ProgressPublisherStub.swift'
watch = ['AsunaTracks/Watch/WatchStore.swift', publisher]
recommendations = ['AsunaTracks/iOS/RecommendationFeed.swift']
suites = {
    'BannerFaceFocus': ([], []),
    'ModelContract': ([], ['Tests/Fixtures']),
    'APITransport': ([], []),
    'NativeFeatures': (['AsunaTracks/Shared/ProfileBio.swift', 'AsunaTracks/Shared/ProgressPublisher.swift'], []),
    'NativeServices': (['AsunaTracks/iOS/CommunityAPI.swift', 'AsunaTracks/iOS/NativeServices.swift'], []),
    'CommunityAPI': (['AsunaTracks/iOS/CommunityAPI.swift'], []),
    'ContinueWatching': (['AsunaTracks/iOS/ContinueWatchingSupport.swift'], []),
    'EpisodeVote': ([], []),
    'RecommendationFeed': (recommendations, ['Tests/Fixtures/discover-recommendations.json']),
    'DiscoverLoading': (recommendations, []),
    'WatchStore': (watch, ['Tests/Fixtures']),
    'WatchTransport': (watch, ['Tests/Fixtures']),
    'WidgetProgressAction': (['AsunaTracks/Shared/WidgetProgressAction.swift', publisher], []),
    'WidgetSchedule': (['AsunaTracks/Widgets/WidgetSchedule.swift'], []),
    'LiveActivityService': (['AsunaTracks/iOS/LiveActivityService.swift'], []),
    'AccountLifecycle': (['AsunaTracks/iOS/AppStore.swift', publisher], []),
}
selected = sys.argv[1:] or list(suites)
with tempfile.TemporaryDirectory(prefix='asuna-native-tests-') as output:
    def run(name):
        extra, args = suites[name]
        binary = str(Path(output) / name)
        command = ['swiftc', '-O', '-module-cache-path', '/tmp/asuna-test-cache', *base,
                   *extra, f'Tests/{name}Tests.swift', '-o', binary]
        build = subprocess.run(command, cwd=root, capture_output=True, text=True)
        if build.returncode:
            return name, False, build.stdout + build.stderr
        result = subprocess.run([binary, *args], cwd=root, capture_output=True, text=True, timeout=90)
        return name, result.returncode == 0, result.stdout + result.stderr
    failed = []
    with ThreadPoolExecutor(max_workers=2) as pool:
        for future in as_completed([pool.submit(run, name) for name in selected]):
            name, ok, log = future.result()
            print(f'{"PASS" if ok else "FAIL"}: {name}', flush=True)
            if not ok:
                failed.append(name)
                print(log[-8000:], flush=True)
    if failed:
        sys.exit(1)
print(f'All {len(selected)} optimized native suites passed.', flush=True)
