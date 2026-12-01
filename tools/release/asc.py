#!/usr/bin/env python3
"""The release's signing, through the App Store Connect API: no Mac and no registered device needed.

An App Store build is signed with an Apple Distribution certificate and an App Store provisioning profile. Xcode's
automatic signing makes them only after a device has been registered, which takes a Mac; this script makes them with
the App Store Connect API key instead, for one build, and removes them afterwards. Builds already uploaded keep working
once the certificate is revoked: Apple signs what it distributes with its own certificate.

    asc.py prepare --out DIR [--label TEXT]
        Checks that the app exists in App Store Connect, then writes DIR/dist.key (the private key), DIR/dist.cer (the
        certificate), DIR/profile.mobileprovision, and DIR/release.json (what to remove afterwards, and the team ID,
        read from the certificate).
    asc.py cleanup --out DIR
        Deletes the profile and revokes the certificate named in DIR/release.json.
    asc.py notes --build NUMBER --text-file FILE [--wait SECONDS]
        Writes FILE as the build's "What to Test" in TestFlight, once App Store Connect knows the build (it waits for it,
        half an hour at most by default).

Environment: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH (the .p8 key file), CRUX_BUNDLE_ID. ASC_API points it elsewhere
(the tests). It uses only Python's standard library and the openssl and curl commands, and it never prints names: the
certificate carries the account holder's.
"""

import argparse
import base64
import json
import os
import re
import subprocess
import sys
import tempfile
import time
import urllib.parse

API = "https://api.appstoreconnect.apple.com"


class Failure(Exception):
    pass


def run(args, input=None):
    p = subprocess.run(args, input=input, capture_output=True)
    if p.returncode != 0:
        raise Failure(f"{args[0]} failed: {p.stderr.decode(errors='replace').strip()}")
    return p.stdout


def b64url(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def der_to_raw(der, size=32):
    """An ECDSA signature as openssl writes it (DER, a sequence of two integers) to the r‖s form JSON Web Tokens use."""

    def length(i):
        n = der[i]
        i += 1
        if n & 0x80:
            k = n & 0x7F
            n = int.from_bytes(der[i:i + k], "big")
            i += k
        return n, i

    if not der or der[0] != 0x30:
        raise Failure("openssl wrote an unexpected signature")
    _, i = length(1)
    raw = b""
    for _ in range(2):
        if der[i] != 0x02:
            raise Failure("openssl wrote an unexpected signature")
        n, i = length(i + 1)
        raw += int.from_bytes(der[i:i + n], "big").to_bytes(size, "big")
        i += n
    return raw


def token(key_id, issuer_id, key_path, now=None):
    """A JSON Web Token for the API, signed with the key (ES256), good for 10 minutes."""
    now = int(time.time() if now is None else now)
    header = {"alg": "ES256", "kid": key_id, "typ": "JWT"}
    claims = {"iss": issuer_id, "iat": now, "exp": now + 600, "aud": "appstoreconnect-v1"}
    part = lambda value: b64url(json.dumps(value, separators=(",", ":")).encode())
    signing_input = part(header) + "." + part(claims)
    der = run(["openssl", "dgst", "-sha256", "-sign", key_path], input=signing_input.encode())
    return signing_input + "." + b64url(der_to_raw(der))


def team_of(cer_path):
    """The team ID, which Apple puts in a certificate's organizational unit (OU); None if it can't be read."""
    try:
        subject = run(["openssl", "x509", "-inform", "DER", "-in", cer_path, "-noout", "-subject"]).decode()
    except Failure:
        return None
    match = re.search(r"\bOU\s*=\s*([A-Z0-9]{10})\b", subject)
    return match.group(1) if match else None


def explain(payload):
    errors = payload.get("errors") if isinstance(payload, dict) else None
    if errors:
        return "; ".join(" ".join(x for x in (e.get("title"), e.get("detail")) if x) for e in errors)
    return json.dumps(payload)[:300]


class Connect:
    def __init__(self, key_id, issuer_id, key_path, api=API):
        self.key_id, self.issuer_id, self.key_path, self.api = key_id, issuer_id, key_path, api.rstrip("/")

    def call(self, method, path, body=None):
        """(status, JSON) of a request. The token goes through a file, so it never shows in the list of processes."""
        fd, headers = tempfile.mkstemp()
        try:
            with os.fdopen(fd, "w") as f:
                f.write(f"Authorization: Bearer {token(self.key_id, self.issuer_id, self.key_path)}\n")
                f.write("Accept: application/json\n")
                if body is not None:
                    f.write("Content-Type: application/json\n")
            args = ["curl", "-sS", "--globoff", "--max-time", "60", "-X", method, "-H", "@" + headers,
                    "-w", "\n%{http_code}", self.api + path]
            if method in ("GET", "DELETE"):
                args += ["--retry", "3"]
            if body is not None:
                args += ["--data-binary", "@-"]
            out = run(args, input=json.dumps(body).encode() if body is not None else None).decode()
        finally:
            os.unlink(headers)
        text, _, status = out.rpartition("\n")
        try:
            payload = json.loads(text) if text.strip() else {}
        except json.JSONDecodeError:
            payload = {"errors": [{"title": "Not JSON", "detail": text[:300]}]}
        status = int(status)
        if status == 401:
            raise Failure("App Store Connect refused the API key (401): check ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_P8.")
        if status == 403:
            raise Failure("The API key isn't allowed to do this (403). Signing needs a team key with the Admin role: "
                          f"{explain(payload)}")
        return status, payload


def prepare(c, bundle_id, out, label):
    os.makedirs(out, exist_ok=True)
    state = {}
    state_path = os.path.join(out, "release.json")

    def save():
        with open(state_path, "w") as f:
            json.dump(state, f)

    query = urllib.parse.quote(bundle_id, safe="")
    status, payload = c.call("GET", f"/v1/apps?filter[bundleId]={query}&fields[apps]=bundleId&limit=200")
    if status != 200:
        raise Failure(f"Couldn't list the apps ({status}): {explain(payload)}")
    if not any(a.get("attributes", {}).get("bundleId") == bundle_id for a in payload.get("data", [])):
        raise Failure("No app in App Store Connect has the bundle ID in CRUX_BUNDLE_ID. Create it first: "
                      "App Store Connect › Apps › + › New App, with that bundle ID.")

    status, payload = c.call("GET", f"/v1/bundleIds?filter[identifier]={query}&limit=200")
    if status != 200:
        raise Failure(f"Couldn't list the bundle IDs ({status}): {explain(payload)}")
    matches = [b for b in payload.get("data", []) if b.get("attributes", {}).get("identifier") == bundle_id]
    if not matches:
        raise Failure("The bundle ID in CRUX_BUNDLE_ID isn't registered: developer.apple.com › Certificates, "
                      "Identifiers & Profiles › Identifiers › +.")
    bundle_ref = matches[0]["id"]

    key, csr = os.path.join(out, "dist.key"), os.path.join(out, "dist.csr")
    run(["openssl", "req", "-new", "-newkey", "rsa:2048", "-nodes", "-keyout", key, "-out", csr,
         "-subj", "/CN=Crux release"])
    os.chmod(key, 0o600)
    with open(csr) as f:
        csr_pem = f.read()

    status, payload = c.call("POST", "/v1/certificates", {"data": {"type": "certificates", "attributes": {
        "certificateType": "DISTRIBUTION", "csrContent": csr_pem}}})
    if status != 201:
        raise Failure(f"Apple didn't make a distribution certificate ({status}): {explain(payload)}. If the team has "
                      "as many as it may, revoke one it no longer uses (Certificates, Identifiers & Profiles › "
                      "Certificates), then run the release again.")
    certificate = payload["data"]
    state["certificate"] = certificate["id"]
    save()
    with open(os.path.join(out, "dist.cer"), "wb") as f:
        f.write(base64.b64decode(certificate["attributes"]["certificateContent"]))
    team = team_of(os.path.join(out, "dist.cer"))
    if team:
        state["team"] = team
        save()

    name = f"Crux release {label}" if label else f"Crux release {int(time.time())}"
    status, payload = c.call("POST", "/v1/profiles", {"data": {
        "type": "profiles",
        "attributes": {"name": name, "profileType": "IOS_APP_STORE"},
        "relationships": {
            "bundleId": {"data": {"type": "bundleIds", "id": bundle_ref}},
            "certificates": {"data": [{"type": "certificates", "id": certificate["id"]}]},
        }}})
    if status != 201:
        raise Failure(f"Apple didn't make the App Store profile ({status}): {explain(payload)}")
    profile = payload["data"]
    state.update(profile=profile["id"], profile_name=profile["attributes"]["name"],
                 profile_uuid=profile["attributes"]["uuid"])
    save()
    with open(os.path.join(out, "profile.mobileprovision"), "wb") as f:
        f.write(base64.b64decode(profile["attributes"]["profileContent"]))
    print(f"Made a distribution certificate and the App Store profile \"{state['profile_name']}\" for this build.")
    return state


def cleanup(c, out):
    state_path = os.path.join(out, "release.json")
    if not os.path.exists(state_path):
        print("Nothing to remove.")
        return
    with open(state_path) as f:
        state = json.load(f)
    failed = []
    for kind, what in (("profiles", "profile"), ("certificates", "certificate")):
        if what not in state:
            continue
        status, payload = c.call("DELETE", f"/v1/{kind}/{state[what]}")
        if status in (204, 404):
            print(f"Removed the build's {what}." if status == 204 else f"The build's {what} was already gone.")
        else:
            failed.append(f"the {what} ({status}: {explain(payload)})")
    if failed:
        raise Failure("Couldn't remove " + " and ".join(failed) + ". Remove it in Certificates, Identifiers & Profiles.")


def app_of(c, bundle_id):
    """The app's (id, primary locale) in App Store Connect."""
    query = urllib.parse.quote(bundle_id, safe="")
    status, payload = c.call("GET", f"/v1/apps?filter[bundleId]={query}&fields[apps]=bundleId,primaryLocale&limit=200")
    if status != 200:
        raise Failure(f"Couldn't list the apps ({status}): {explain(payload)}")
    for a in payload.get("data", []):
        if a.get("attributes", {}).get("bundleId") == bundle_id:
            return a["id"], a["attributes"].get("primaryLocale") or "en-US"
    raise Failure("No app in App Store Connect has the bundle ID in CRUX_BUNDLE_ID.")


def notes(c, bundle_id, build_number, text, wait=1800, every=30, sleep=time.sleep, clock=time.monotonic):
    """Writes the build's "What to Test", waiting for App Store Connect to know the build (it appears a few minutes after
    the upload) and retrying while it won't take the notes yet."""
    app, locale = app_of(c, bundle_id)
    text = text.strip()[:4000]
    deadline = clock() + wait
    version = urllib.parse.quote(build_number, safe="")
    build = None
    while build is None:
        status, payload = c.call("GET", f"/v1/builds?filter[app]={app}&filter[version]={version}&limit=1")
        if status == 200 and payload.get("data"):
            build = payload["data"][0]["id"]
        elif clock() >= deadline:
            raise Failure(f"Build {build_number} didn't show up in App Store Connect within {wait // 60} minutes.")
        else:
            sleep(every)
    while True:
        status, payload = c.call("GET", f"/v1/builds/{build}/betaBuildLocalizations?limit=50")
        found = payload.get("data", []) if status == 200 else []
        if found:
            mine = next((x for x in found if x.get("attributes", {}).get("locale") == locale), found[0])
            status, payload = c.call("PATCH", f"/v1/betaBuildLocalizations/{mine['id']}", {"data": {
                "type": "betaBuildLocalizations", "id": mine["id"], "attributes": {"whatsNew": text}}})
            done = status == 200
        else:
            status, payload = c.call("POST", "/v1/betaBuildLocalizations", {"data": {
                "type": "betaBuildLocalizations", "attributes": {"locale": locale, "whatsNew": text},
                "relationships": {"build": {"data": {"type": "builds", "id": build}}}}})
            done = status == 201
        if done:
            print(f"Wrote what to test for build {build_number}.")
            return build
        if clock() >= deadline:
            raise Failure(f"App Store Connect didn't take what to test for build {build_number} ({status}): {explain(payload)}")
        sleep(every)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("action", choices=["prepare", "cleanup", "notes"])
    parser.add_argument("--out", help="the folder for the key, certificate and profile")
    parser.add_argument("--label", default="", help="what the profile's name ends with, such as the run number")
    parser.add_argument("--build", help="notes: the build number, as uploaded")
    parser.add_argument("--text-file", help="notes: the file with what to test")
    parser.add_argument("--wait", type=int, default=1800, help="notes: how long to wait for the build, in seconds")
    args = parser.parse_args(argv)
    if args.action in ("prepare", "cleanup") and not args.out:
        parser.error("--out is needed")
    if args.action == "notes" and not (args.build and args.text_file):
        parser.error("--build and --text-file are needed")
    names = ["ASC_KEY_ID", "ASC_ISSUER_ID", "ASC_KEY_PATH"] + (["CRUX_BUNDLE_ID"] if args.action != "cleanup" else [])
    missing = [n for n in names if not os.environ.get(n)]
    try:
        if missing:
            raise Failure("Missing " + ", ".join(missing) + ".")
        c = Connect(os.environ["ASC_KEY_ID"], os.environ["ASC_ISSUER_ID"], os.environ["ASC_KEY_PATH"],
                    os.environ.get("ASC_API", API))
        if args.action == "prepare":
            prepare(c, os.environ["CRUX_BUNDLE_ID"], args.out, args.label)
        elif args.action == "notes":
            with open(args.text_file) as f:
                notes(c, os.environ["CRUX_BUNDLE_ID"], args.build, f.read(), wait=args.wait)
        else:
            cleanup(c, args.out)
    except Failure as e:
        print(f"::error::{e}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
