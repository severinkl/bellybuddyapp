#!/usr/bin/env python3
"""Submit an uploaded iOS build for App Store review, released on approval.

Run by deploy.yml after the TestFlight upload. Steps:
  1. wait until App Store Connect has processed the build,
  2. find or create the App Store version for the pubspec version string
     (an editable version with another string is renamed),
  3. attach the build, set release type AFTER_APPROVAL (live in every
     country of the app's availability as soon as Apple approves),
  4. set "What's New" from distribution/whatsnew/whatsnew-de-DE,
  5. make sure App Review Information exists (copied from the newest
     earlier version: contact, demo account, notes),
  6. add the version to the open review submission (or a new one) and
     submit it.

Env: ASC_ISSUER_ID, ASC_KEY_ID, ASC_PRIVATE_KEY, BUNDLE_ID, VERSION,
BUILD_NUMBER. Optional: WHATS_NEW_FILE, PROCESSING_TIMEOUT_MIN (default 60).
"""

from __future__ import annotations

import os
import sys
import time

import jwt
import requests

API = "https://api.appstoreconnect.apple.com/v1"
EDITABLE_STATES = {
    "PREPARE_FOR_SUBMISSION",
    "DEVELOPER_REJECTED",
    "REJECTED",
    "METADATA_REJECTED",
    "INVALID_BINARY",
}
IN_FLIGHT_SUBMISSION = {"WAITING_FOR_REVIEW", "IN_REVIEW", "UNRESOLVED_ISSUES"}
# Attributes App Store Connect accepts when creating appStoreReviewDetails.
REVIEW_FIELDS = (
    "contactFirstName",
    "contactLastName",
    "contactPhone",
    "contactEmail",
    "demoAccountName",
    "demoAccountPassword",
    "demoAccountRequired",
    "notes",
)


def env(name: str, default: str | None = None) -> str:
    value = os.environ.get(name, default)
    if not value:
        sys.exit(f"::error::{name} is not set")
    return value


class Asc:
    def __init__(self) -> None:
        self.issuer = env("ASC_ISSUER_ID")
        self.key_id = env("ASC_KEY_ID")
        self.key = env("ASC_PRIVATE_KEY")
        self.session = requests.Session()

    def _token(self) -> str:
        now = int(time.time())
        return jwt.encode(
            {"iss": self.issuer, "iat": now, "exp": now + 15 * 60, "aud": "appstoreconnect-v1"},
            self.key,
            algorithm="ES256",
            headers={"kid": self.key_id, "typ": "JWT"},
        )

    def call(self, method: str, path: str, *, ok404: bool = False, **kw) -> dict | None:
        url = path if path.startswith("http") else f"{API}{path}"
        resp = self.session.request(
            method, url, headers={"Authorization": f"Bearer {self._token()}"}, timeout=60, **kw
        )
        if ok404 and resp.status_code == 404:
            return None
        if resp.status_code >= 400:
            raise RuntimeError(f"{method} {path} -> {resp.status_code}: {resp.text}")
        return resp.json() if resp.content else {}

    def get(self, path: str, **params) -> dict:
        return self.call("GET", path, params=params)  # type: ignore[return-value]

    def post(self, path: str, data: dict) -> dict:
        return self.call("POST", path, json={"data": data})  # type: ignore[return-value]

    def patch(self, path: str, data: dict) -> dict:
        return self.call("PATCH", path, json={"data": data})  # type: ignore[return-value]


def wait_for_build(asc: Asc, app_id: str, version: str, build_number: str, timeout_min: int) -> str:
    deadline = time.time() + timeout_min * 60
    while True:
        builds = asc.get(
            "/builds",
            **{
                "filter[app]": app_id,
                "filter[version]": build_number,
                "filter[preReleaseVersion.version]": version,
            },
        )["data"]
        state = builds[0]["attributes"]["processingState"] if builds else "NOT_FOUND"
        print(f"build {version} ({build_number}): {state}", flush=True)
        if state == "VALID":
            return builds[0]["id"]
        if state in {"FAILED", "INVALID"}:
            sys.exit(f"::error::build {build_number} processing ended in {state}")
        if time.time() > deadline:
            sys.exit(f"::error::build {build_number} not processed after {timeout_min} min")
        time.sleep(60)


def version_state(v: dict) -> str:
    attrs = v["attributes"]
    return attrs.get("appVersionState") or attrs.get("appStoreState") or ""


def find_or_create_version(asc: Asc, app_id: str, version: str, build_id: str) -> str:
    versions = asc.get(f"/apps/{app_id}/appStoreVersions", **{"filter[platform]": "IOS", "limit": 200})["data"]
    same = [v for v in versions if v["attributes"]["versionString"] == version]
    editable = [v for v in versions if v["attributes"].get("appStoreState") in EDITABLE_STATES
                or version_state(v) in EDITABLE_STATES]
    target = same[0] if same else (editable[0] if editable else None)
    attrs = {"versionString": version, "releaseType": "AFTER_APPROVAL"}
    rel = {"build": {"data": {"type": "builds", "id": build_id}}}
    if target is None:
        created = asc.post(
            "/appStoreVersions",
            {
                "type": "appStoreVersions",
                "attributes": {"platform": "IOS", **attrs},
                "relationships": {"app": {"data": {"type": "apps", "id": app_id}}, **rel},
            },
        )
        print(f"created App Store version {version}")
        return created["data"]["id"]
    state = version_state(target)
    if target not in editable:
        sys.exit(f"::error::version {version} exists in state {state} and cannot take a new build")
    asc.patch(
        f"/appStoreVersions/{target['id']}",
        {"type": "appStoreVersions", "id": target["id"], "attributes": attrs, "relationships": rel},
    )
    print(f"updated App Store version {target['attributes']['versionString']} -> {version} ({state})")
    return target["id"]


def set_whats_new(asc: Asc, version_id: str, text: str) -> None:
    locs = asc.get(f"/appStoreVersions/{version_id}/appStoreVersionLocalizations")["data"]
    for loc in locs:
        try:
            asc.patch(
                f"/appStoreVersionLocalizations/{loc['id']}",
                {"type": "appStoreVersionLocalizations", "id": loc["id"], "attributes": {"whatsNew": text}},
            )
            print(f"whatsNew set for {loc['attributes']['locale']}")
        except RuntimeError as err:
            # The app's first App Store version has no "What's New" field.
            print(f"::warning::whatsNew not set for {loc['attributes']['locale']}: {err}")


def ensure_review_detail(asc: Asc, app_id: str, version_id: str) -> None:
    current = asc.call("GET", f"/appStoreVersions/{version_id}/appStoreReviewDetail", ok404=True)
    if current and current.get("data"):
        print("App Review Information present")
        return
    versions = asc.get(f"/apps/{app_id}/appStoreVersions", **{"filter[platform]": "IOS", "limit": 200})["data"]
    for v in versions:
        if v["id"] == version_id:
            continue
        prev = asc.call("GET", f"/appStoreVersions/{v['id']}/appStoreReviewDetail", ok404=True)
        if prev and prev.get("data"):
            src = prev["data"]["attributes"]
            attrs = {k: src[k] for k in REVIEW_FIELDS if src.get(k) is not None}
            asc.post(
                "/appStoreReviewDetails",
                {
                    "type": "appStoreReviewDetails",
                    "attributes": attrs,
                    "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": version_id}}},
                },
            )
            print(f"App Review Information copied from {v['attributes']['versionString']}")
            return
    sys.exit("::error::no App Review Information to copy; fill it in App Store Connect once")


def submit(asc: Asc, app_id: str, version_id: str) -> None:
    subs = asc.get(
        "/reviewSubmissions",
        **{"filter[app]": app_id, "filter[platform]": "IOS", "include": "items", "limit": 50},
    )["data"]
    in_flight = [s for s in subs if s["attributes"]["state"] in IN_FLIGHT_SUBMISSION]
    if in_flight:
        sys.exit(
            "::error::a review submission is already "
            f"{in_flight[0]['attributes']['state']}; the build is attached, "
            "submit it in App Store Connect once that review is done"
        )
    draft = next((s for s in subs if s["attributes"]["state"] == "READY_FOR_REVIEW"), None)
    if draft is None:
        draft = asc.post(
            "/reviewSubmissions",
            {
                "type": "reviewSubmissions",
                "attributes": {"platform": "IOS"},
                "relationships": {"app": {"data": {"type": "apps", "id": app_id}}},
            },
        )["data"]
        print("created review submission")
    items = asc.get(f"/reviewSubmissions/{draft['id']}/items", include="appStoreVersion")["data"]
    has_version = any(
        (i.get("relationships", {}).get("appStoreVersion", {}).get("data") or {}).get("id") == version_id
        for i in items
    )
    if not has_version:
        asc.post(
            "/reviewSubmissionItems",
            {
                "type": "reviewSubmissionItems",
                "relationships": {
                    "reviewSubmission": {"data": {"type": "reviewSubmissions", "id": draft["id"]}},
                    "appStoreVersion": {"data": {"type": "appStoreVersions", "id": version_id}},
                },
            },
        )
        print("added version to review submission")
    asc.patch(
        f"/reviewSubmissions/{draft['id']}",
        {"type": "reviewSubmissions", "id": draft["id"], "attributes": {"submitted": True}},
    )
    print("submitted for App Review; release type AFTER_APPROVAL")


def main() -> None:
    asc = Asc()
    bundle_id = env("BUNDLE_ID")
    version = env("VERSION")
    build_number = env("BUILD_NUMBER")
    whats_new_file = os.environ.get("WHATS_NEW_FILE", "distribution/whatsnew/whatsnew-de-DE")
    timeout_min = int(os.environ.get("PROCESSING_TIMEOUT_MIN", "60"))

    apps = asc.get("/apps", **{"filter[bundleId]": bundle_id})["data"]
    if not apps:
        sys.exit(f"::error::no app with bundle id {bundle_id}")
    app_id = apps[0]["id"]

    build_id = wait_for_build(asc, app_id, version, build_number, timeout_min)
    version_id = find_or_create_version(asc, app_id, version, build_id)
    with open(whats_new_file, encoding="utf-8") as fh:
        set_whats_new(asc, version_id, fh.read().strip())
    ensure_review_detail(asc, app_id, version_id)
    submit(asc, app_id, version_id)


if __name__ == "__main__":
    main()
