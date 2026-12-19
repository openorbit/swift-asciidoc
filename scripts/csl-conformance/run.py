#!/usr/bin/env python3
# Copyright (c) 2026 Mattias Holm
# SPDX-License-Identifier: Apache-2.0
"""Run pinned CSL fixtures against the in-process Swift processor (stdlib only)."""
import argparse
from collections import Counter
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys

REPO = Path(__file__).resolve().parents[2]
MANIFEST = Path(__file__).with_name("upstream.json")
BASELINE = REPO / "Tests/AsciiDocBibliographyTests/Resources/Conformance/baseline.json"


def command(*args, **kwargs):
    return subprocess.run(args, check=True, **kwargs)


def verify_suite(suite, manifest):
    actual = subprocess.check_output(["git", "-C", str(suite), "rev-parse", "HEAD"], text=True).strip()
    if actual != manifest["revision"]:
        raise ValueError(f"Expected upstream revision {manifest['revision']}; found {actual}. No checkout was changed.")
    folder = suite / manifest["fixtureDirectory"]
    fixtures = sorted(folder.glob("*.json"), key=lambda path: path.name)
    digest = hashlib.sha256()
    for path in fixtures:
        digest.update((path.name + "\0" + hashlib.sha256(path.read_bytes()).hexdigest() + "\n").encode())
    if len(fixtures) != manifest["fixtureCount"] or digest.hexdigest() != manifest["fixtureTreeSHA256"]:
        raise ValueError("Pinned fixture inventory/checksums differ. Restore the checkout or review and explicitly update the pin.")
    return folder


def write_summary(report, path):
    counts = report["counts"]
    lines = ["# CSL upstream fixture baseline", "", f"Revision: `{report['revision']}`", "",
             "This is an observed regression baseline, not a CSL compliance percentage.", "",
             "| Outcome | Fixtures |", "| --- | ---: |"]
    lines += [f"| {status} | {counts[status]} |" for status in ["passed", "mismatch", "unsupported", "unadapted", "error"]]
    overview = "\n".join(lines) + "\n"
    lines += ["", "## Families", "", "| Family | Passed | Mismatch | Unsupported | Unadapted | Error |", "| --- | ---: | ---: | ---: | ---: | ---: |"]
    for family, values in sorted(report["families"].items()):
        lines.append("| " + family + " | " + " | ".join(str(values.get(status, 0)) for status in ["passed", "mismatch", "unsupported", "unadapted", "error"]) + " |")
    lines += ["", "## Output mismatches", ""]
    for value in report["observations"]:
        if value["status"] != "mismatch":
            continue
        lines += [f"### {value['id']}", "", "Expected canonical HTML:", "```html", value["expected"], "```",
                  "Actual canonical HTML:", "```html", value["actual"], "```", ""]
    reasons = Counter((value["stage"], value["reason"]) for value in report["observations"] if value["status"] in ["unsupported", "unadapted"])
    lines += ["## Blocking reasons", ""]
    lines += [f"- {count} at {stage}: {reason}" for (stage, reason), count in reasons.most_common()]
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    return overview


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--suite", type=Path, default=REPO / ".cache/csl-conformance/upstream",
                        help="Existing pinned upstream Git checkout; default cache is fetched when missing")
    parser.add_argument("--report", type=Path, default=REPO / "output/csl/conformance.json")
    parser.add_argument("--offline", action="store_true", help="Require an existing checkout; perform no network operations")
    parser.add_argument("--record-baseline", action="store_true", help="Record observed statuses/output fingerprints after review")
    args = parser.parse_args()
    if args.report.resolve() in [BASELINE.resolve(), MANIFEST.resolve()]:
        parser.error("The report must not overwrite the baseline or upstream pin")
    manifest = json.loads(MANIFEST.read_text(encoding="utf-8"))
    suite = args.suite.resolve()
    if not suite.exists():
        if args.offline:
            parser.error(f"No cached checkout at {suite}; omit --offline for the initial fetch")
        suite.parent.mkdir(parents=True, exist_ok=True)
        command("git", "init", str(suite))
        command("git", "-C", str(suite), "remote", "add", "origin", manifest["repository"])
        command("git", "-C", str(suite), "fetch", "--depth", "1", "origin", manifest["revision"])
        command("git", "-c", "core.autocrlf=false", "-C", str(suite), "checkout", "--detach", "FETCH_HEAD")
    folder = verify_suite(suite, manifest)
    env = os.environ.copy()
    env.update(CSL_CONFORMANCE_ROOT=str(folder), CSL_CONFORMANCE_REPORT=str(args.report.resolve()),
               CSL_CONFORMANCE_MANIFEST=str(MANIFEST), CSL_CONFORMANCE_BASELINE=str(BASELINE),
               CSL_CONFORMANCE_RECORD="1" if args.record_baseline else "0")
    if sys.platform == "darwin" and "PKG_CONFIG_PATH" not in env:
        try:
            brew = subprocess.check_output(["brew", "--prefix"], text=True).strip()
            env["PKG_CONFIG_PATH"] = ":".join([brew + "/lib/pkgconfig", brew + "/opt/harfbuzz/lib/pkgconfig", brew + "/opt/libpng/lib/pkgconfig"])
        except FileNotFoundError:
            pass
    args.report.unlink(missing_ok=True)
    args.report.with_suffix(".md").unlink(missing_ok=True)
    result = subprocess.run(["swift", "test", "--package-path", str(REPO), "--filter", "CSLUpstreamConformanceTests"], env=env)
    if args.report.exists():
        report = json.loads(args.report.read_text(encoding="utf-8"))
        summary = write_summary(report, args.report.with_suffix(".md"))
        if os.environ.get("GITHUB_STEP_SUMMARY"):
            with open(os.environ["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as stream:
                stream.write(summary)
        print(json.dumps({"revision": report["revision"], "counts": report["counts"], "report": str(args.report.resolve())}, indent=2))
    return result.returncode


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (ValueError, subprocess.CalledProcessError) as error:
        print(f"CSL conformance: {error}", file=sys.stderr)
        sys.exit(1)
