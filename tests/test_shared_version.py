"""The NVDA add-on and the iOS and Mac app share one version and build number."""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "addon"))
from build_synth import addon_version, build_number


def main():
    project = (ROOT / "apple/project.yml").read_text(encoding="utf-8")
    app = re.search(r"^ +MARKETING_VERSION: (\S+)$", project, re.M)[1]
    unit = (ROOT / "apple/Extension/ReLoqAudioUnit.swift").read_text(encoding="utf-8")
    fallback = re.search(r'\?\? "(\d+\.\d+\.\d+)"', unit)[1]
    # Apple allows only numbers, so a -dev or -rc suffix exists in NVDA alone.
    assert addon_version().split("-")[0] == app == fallback, (addon_version(), app, fallback)
    print(f"NVDA add-on and Apple app: {app} (build {build_number()})")


if __name__ == "__main__":
    main()
