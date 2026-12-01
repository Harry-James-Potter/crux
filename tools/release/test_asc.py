"""Tests for asc.py against a stand-in for the App Store Connect API: python3 -m unittest discover -s tools/release"""

import base64
import json
import os
import subprocess
import sys
import tempfile
import threading
import unittest
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import asc  # noqa: E402

BUNDLE = "com.example.crux"
TEAM = "ABCDE12345"
PROFILE = b"profile bytes"
CERT = b""  # a certificate like Apple's, with the team in its OU, made in setUpClass


def openssl(*args, input=None):
    return subprocess.run(["openssl", *args], input=input, capture_output=True, check=True).stdout


def raw_to_der(raw):
    def integer(b):
        b = b.lstrip(b"\x00") or b"\x00"
        if b[0] & 0x80:
            b = b"\x00" + b
        return b"\x02" + bytes([len(b)]) + b

    body = integer(raw[:32]) + integer(raw[32:])
    return b"\x30" + bytes([len(body)]) + body


def unb64url(text):
    return base64.urlsafe_b64decode(text + "=" * (-len(text) % 4))


class Stand(BaseHTTPRequestHandler):
    """What the tests need of App Store Connect. `answers` maps (method, path) to (status, body)."""

    answers = {}
    seen = []
    public_key = ""

    def log_message(self, *args):
        pass

    def handle_any(self, method):
        url = urllib.parse.urlsplit(self.path)
        length = int(self.headers.get("Content-Length") or 0)
        body = json.loads(self.rfile.read(length)) if length else None
        Stand.seen.append({"method": method, "path": url.path, "query": urllib.parse.parse_qs(url.query),
                           "body": body, "token": self.headers.get("Authorization", "")})
        found = Stand.answers.get((method, url.path), (404, {"errors": [{"title": "Not found"}]}))
        if isinstance(found, list):  # answers in turn, the last one again and again
            found = found.pop(0) if len(found) > 1 else found[0]
        status, answer = found
        data = json.dumps(answer).encode() if answer is not None else b""
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        self.handle_any("GET")

    def do_POST(self):
        self.handle_any("POST")

    def do_DELETE(self):
        self.handle_any("DELETE")

    def do_PATCH(self):
        self.handle_any("PATCH")


def make_certificate(folder):
    """A self-signed stand-in for an Apple Distribution certificate: the team ID in OU, a made-up name."""
    key, cer = os.path.join(folder, "stand.key"), os.path.join(folder, "stand.cer")
    openssl("req", "-x509", "-newkey", "rsa:2048", "-nodes", "-keyout", key, "-outform", "DER", "-out", cer, "-days", "1",
            "-subj", f"/UID=com.example/CN=Apple Distribution: A Person ({TEAM})/OU={TEAM}/O=A Person/C=US")
    with open(cer, "rb") as f:
        return f.read()


def happy_answers():
    return {
        ("GET", "/v1/apps"): (200, {"data": [
            {"type": "apps", "id": "A1", "attributes": {"bundleId": BUNDLE + ".widget"}},
            {"type": "apps", "id": "A2", "attributes": {"bundleId": BUNDLE}}]}),
        ("GET", "/v1/bundleIds"): (200, {"data": [
            {"type": "bundleIds", "id": "B1", "attributes": {"identifier": BUNDLE + ".tests"}},
            {"type": "bundleIds", "id": "B2", "attributes": {"identifier": BUNDLE}}]}),
        ("POST", "/v1/certificates"): (201, {"data": {"type": "certificates", "id": "C1", "attributes": {
            "certificateContent": base64.b64encode(CERT).decode(), "name": "Apple Distribution: A Person"}}}),
        ("POST", "/v1/profiles"): (201, {"data": {"type": "profiles", "id": "P1", "attributes": {
            "name": "Crux release 12.1", "uuid": "0F0E-UUID", "profileContent": base64.b64encode(PROFILE).decode()}}}),
        ("DELETE", "/v1/profiles/P1"): (204, None),
        ("DELETE", "/v1/certificates/C1"): (204, None),
    }


class ReleaseSigningTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.dir = tempfile.mkdtemp()
        ec = os.path.join(cls.dir, "ec.pem")
        cls.key = os.path.join(cls.dir, "AuthKey_TESTKEY.p8")
        cls.pub = os.path.join(cls.dir, "pub.pem")
        openssl("ecparam", "-name", "prime256v1", "-genkey", "-noout", "-out", ec)
        openssl("pkcs8", "-topk8", "-nocrypt", "-in", ec, "-out", cls.key)  # as Apple's .p8 files
        openssl("ec", "-in", ec, "-pubout", "-out", cls.pub)
        global CERT
        CERT = make_certificate(cls.dir)
        cls.server = ThreadingHTTPServer(("127.0.0.1", 0), Stand)
        threading.Thread(target=cls.server.serve_forever, daemon=True).start()
        cls.env = {"ASC_KEY_ID": "TESTKEY", "ASC_ISSUER_ID": "issuer-1", "ASC_KEY_PATH": cls.key,
                   "CRUX_BUNDLE_ID": BUNDLE, "ASC_API": f"http://127.0.0.1:{cls.server.server_port}",
                   "no_proxy": "127.0.0.1", "NO_PROXY": "127.0.0.1"}

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()

    def setUp(self):
        Stand.answers = happy_answers()
        Stand.seen = []
        self.out = tempfile.mkdtemp(dir=self.dir)
        self.saved = {k: os.environ.get(k) for k in self.env}
        os.environ.update(self.env)

    def tearDown(self):
        for k, v in self.saved.items():
            if v is None:
                os.environ.pop(k, None)
            else:
                os.environ[k] = v

    def verify(self, signing_input, raw):
        sig = os.path.join(self.dir, "sig.der")
        with open(sig, "wb") as f:
            f.write(raw_to_der(raw))
        p = subprocess.run(["openssl", "dgst", "-sha256", "-verify", self.pub, "-signature", sig],
                           input=signing_input, capture_output=True)
        return p.returncode == 0

    def run_main(self, *argv):
        with tempfile.TemporaryFile("w+") as err:
            old, sys.stderr = sys.stderr, err
            try:
                code = asc.main(list(argv))
            finally:
                sys.stderr = old
            err.seek(0)
            return code, err.read()

    # The token

    def test_signatures_become_64_bytes_that_still_verify(self):
        for i in range(48):
            message = f"message {i}".encode()
            raw = asc.der_to_raw(openssl("dgst", "-sha256", "-sign", self.key, input=message))
            self.assertEqual(len(raw), 64)
            self.assertTrue(self.verify(message, raw))

    def test_short_and_padded_integers(self):
        # r = 1 (one byte), s with its top bit set (a leading zero byte in DER).
        s = (1 << 255) + 5
        der = raw_to_der((1).to_bytes(32, "big") + s.to_bytes(32, "big"))
        self.assertEqual(der[3], 1)
        self.assertEqual(asc.der_to_raw(der), (1).to_bytes(32, "big") + s.to_bytes(32, "big"))

    def test_the_token_is_what_app_store_connect_asks_for(self):
        jwt = asc.token("TESTKEY", "issuer-1", self.key, now=1_800_000_000)
        header, claims, signature = jwt.split(".")
        self.assertEqual(json.loads(unb64url(header)), {"alg": "ES256", "kid": "TESTKEY", "typ": "JWT"})
        self.assertEqual(json.loads(unb64url(claims)),
                         {"iss": "issuer-1", "iat": 1_800_000_000, "exp": 1_800_000_600, "aud": "appstoreconnect-v1"})
        self.assertNotIn("=", jwt)
        self.assertTrue(self.verify(f"{header}.{claims}".encode(), unb64url(signature)))

    # Making and removing the certificate and profile

    def test_prepare_then_cleanup(self):
        code, err = self.run_main("prepare", "--out", self.out, "--label", "12.1")
        self.assertEqual(code, 0, err)
        with open(os.path.join(self.out, "dist.cer"), "rb") as f:
            self.assertEqual(f.read(), CERT)
        with open(os.path.join(self.out, "profile.mobileprovision"), "rb") as f:
            self.assertEqual(f.read(), PROFILE)
        self.assertEqual(os.stat(os.path.join(self.out, "dist.key")).st_mode & 0o777, 0o600)
        with open(os.path.join(self.out, "release.json")) as f:
            self.assertEqual(json.load(f), {"certificate": "C1", "team": TEAM, "profile": "P1",
                                            "profile_name": "Crux release 12.1", "profile_uuid": "0F0E-UUID"})

        apps, ids, cert, profile = Stand.seen
        self.assertEqual((apps["method"], apps["path"], apps["query"]["filter[bundleId]"]), ("GET", "/v1/apps", [BUNDLE]))
        self.assertEqual(ids["query"]["filter[identifier]"], [BUNDLE])
        self.assertEqual(cert["body"]["data"]["attributes"]["certificateType"], "DISTRIBUTION")
        self.assertTrue(cert["body"]["data"]["attributes"]["csrContent"].startswith("-----BEGIN CERTIFICATE REQUEST-----"))
        self.assertEqual(profile["body"], {"data": {
            "type": "profiles", "attributes": {"name": "Crux release 12.1", "profileType": "IOS_APP_STORE"},
            "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": "B2"}},
                              "certificates": {"data": [{"type": "certificates", "id": "C1"}]}}}})
        for request in Stand.seen:
            header, claims, signature = request["token"].removeprefix("Bearer ").split(".")
            self.assertTrue(self.verify(f"{header}.{claims}".encode(), unb64url(signature)))

        Stand.seen = []
        code, err = self.run_main("cleanup", "--out", self.out)
        self.assertEqual(code, 0, err)
        self.assertEqual([(r["method"], r["path"]) for r in Stand.seen],
                         [("DELETE", "/v1/profiles/P1"), ("DELETE", "/v1/certificates/C1")])

    def test_no_app_record_stops_before_making_anything(self):
        Stand.answers[("GET", "/v1/apps")] = (200, {"data": [{"id": "A1", "attributes": {"bundleId": BUNDLE + ".widget"}}]})
        code, err = self.run_main("prepare", "--out", self.out)
        self.assertEqual(code, 1)
        self.assertIn("No app in App Store Connect has the bundle ID", err)
        self.assertEqual([r["method"] for r in Stand.seen], ["GET"])

    def test_a_refused_profile_leaves_the_certificate_to_revoke(self):
        Stand.answers[("POST", "/v1/profiles")] = (409, {"errors": [{"title": "Conflict", "detail": "Bad profile"}]})
        code, err = self.run_main("prepare", "--out", self.out, "--label", "3.1")
        self.assertEqual(code, 1)
        self.assertIn("Bad profile", err)
        with open(os.path.join(self.out, "release.json")) as f:
            self.assertEqual(json.load(f), {"certificate": "C1", "team": TEAM})
        Stand.seen = []
        self.assertEqual(self.run_main("cleanup", "--out", self.out)[0], 0)
        self.assertEqual([(r["method"], r["path"]) for r in Stand.seen], [("DELETE", "/v1/certificates/C1")])

    def test_a_refused_key_says_which_secrets_to_check(self):
        Stand.answers[("GET", "/v1/apps")] = (401, {"errors": [{"title": "Unauthorized"}]})
        code, err = self.run_main("prepare", "--out", self.out)
        self.assertEqual(code, 1)
        self.assertIn("ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_P8", err)

    def test_a_key_without_admin_says_so(self):
        Stand.answers[("POST", "/v1/certificates")] = (403, {"errors": [{"title": "Forbidden"}]})
        code, err = self.run_main("prepare", "--out", self.out)
        self.assertEqual(code, 1)
        self.assertIn("Admin role", err)

    def test_the_team_comes_from_the_certificate(self):
        path = os.path.join(self.out, "c.cer")
        with open(path, "wb") as f:
            f.write(CERT)
        self.assertEqual(asc.team_of(path), TEAM)
        with open(path, "wb") as f:
            f.write(b"not a certificate")
        self.assertIsNone(asc.team_of(path))

    def test_cleanup_when_already_removed(self):
        with open(os.path.join(self.out, "release.json"), "w") as f:
            json.dump({"certificate": "C9", "profile": "P9"}, f)
        Stand.answers[("DELETE", "/v1/profiles/P9")] = (404, {"errors": [{"title": "Not found"}]})
        Stand.answers[("DELETE", "/v1/certificates/C9")] = (204, None)
        self.assertEqual(self.run_main("cleanup", "--out", self.out)[0], 0)

    def test_cleanup_with_nothing_made(self):
        self.assertEqual(self.run_main("cleanup", "--out", self.out)[0], 0)
        self.assertEqual(Stand.seen, [])

    # What to Test

    def notes_answers(self):
        Stand.answers[("GET", "/v1/apps")] = (200, {"data": [
            {"type": "apps", "id": "A2", "attributes": {"bundleId": BUNDLE, "primaryLocale": "fr-FR"}}]})
        Stand.answers[("GET", "/v1/builds")] = [(200, {"data": []}), (200, {"data": []}),
                                                (200, {"data": [{"type": "builds", "id": "BLD1"}]})]
        Stand.answers[("GET", "/v1/builds/BLD1/betaBuildLocalizations")] = (200, {"data": []})
        Stand.answers[("POST", "/v1/betaBuildLocalizations")] = (201, {"data": {"type": "betaBuildLocalizations", "id": "L1"}})

    def connect(self):
        return asc.Connect("TESTKEY", "issuer-1", self.key, self.env["ASC_API"])

    def test_notes_wait_for_the_build_then_go_in_the_apps_language(self):
        self.notes_answers()
        waits = []
        build = asc.notes(self.connect(), BUNDLE, "20261124.1015", "  Candidate build.\n\n- Plans  ", wait=600, every=30,
                          sleep=waits.append)
        self.assertEqual(build, "BLD1")
        self.assertEqual(waits, [30, 30])
        builds = [r for r in Stand.seen if r["path"] == "/v1/builds"]
        self.assertEqual(len(builds), 3)
        self.assertEqual(builds[0]["query"]["filter[app]"], ["A2"])
        self.assertEqual(builds[0]["query"]["filter[version]"], ["20261124.1015"])
        post = Stand.seen[-1]
        self.assertEqual((post["method"], post["path"]), ("POST", "/v1/betaBuildLocalizations"))
        self.assertEqual(post["body"], {"data": {
            "type": "betaBuildLocalizations", "attributes": {"locale": "fr-FR", "whatsNew": "Candidate build.\n\n- Plans"},
            "relationships": {"build": {"data": {"type": "builds", "id": "BLD1"}}}}})

    def test_notes_replace_what_the_build_already_has(self):
        self.notes_answers()
        Stand.answers[("GET", "/v1/builds")] = (200, {"data": [{"type": "builds", "id": "BLD1"}]})
        Stand.answers[("GET", "/v1/builds/BLD1/betaBuildLocalizations")] = (200, {"data": [
            {"type": "betaBuildLocalizations", "id": "L0", "attributes": {"locale": "en-US"}},
            {"type": "betaBuildLocalizations", "id": "L2", "attributes": {"locale": "fr-FR"}}]})
        Stand.answers[("PATCH", "/v1/betaBuildLocalizations/L2")] = (200, {"data": {"type": "betaBuildLocalizations", "id": "L2"}})
        asc.notes(self.connect(), BUNDLE, "7.1", "Release build.", sleep=lambda s: None)
        patch = Stand.seen[-1]
        self.assertEqual((patch["method"], patch["path"]), ("PATCH", "/v1/betaBuildLocalizations/L2"))
        self.assertEqual(patch["body"]["data"]["attributes"], {"whatsNew": "Release build."})

    def test_notes_retry_while_the_build_is_processing(self):
        self.notes_answers()
        Stand.answers[("GET", "/v1/builds")] = (200, {"data": [{"type": "builds", "id": "BLD1"}]})
        Stand.answers[("POST", "/v1/betaBuildLocalizations")] = [
            (409, {"errors": [{"title": "Conflict", "detail": "The build is still processing"}]}),
            (201, {"data": {"type": "betaBuildLocalizations", "id": "L1"}})]
        waits = []
        asc.notes(self.connect(), BUNDLE, "7.1", "Release build.", every=45, sleep=waits.append)
        self.assertEqual(waits, [45])
        self.assertEqual([r["method"] for r in Stand.seen if r["path"] == "/v1/betaBuildLocalizations"], ["POST", "POST"])

    def test_notes_give_up_when_the_build_never_shows(self):
        self.notes_answers()
        Stand.answers[("GET", "/v1/builds")] = (200, {"data": []})
        now = [0.0]

        def sleep(seconds):
            now[0] += seconds

        with self.assertRaises(asc.Failure) as e:
            asc.notes(self.connect(), BUNDLE, "7.1", "x", wait=120, every=30, sleep=sleep, clock=lambda: now[0])
        self.assertIn("didn't show up in App Store Connect within 2 minutes", str(e.exception))
        self.assertEqual(len([r for r in Stand.seen if r["path"] == "/v1/builds"]), 5)

    def test_notes_from_the_command_line(self):
        self.notes_answers()
        Stand.answers[("GET", "/v1/builds")] = (200, {"data": [{"type": "builds", "id": "BLD1"}]})
        path = os.path.join(self.out, "notes.txt")
        with open(path, "w") as f:
            f.write("Candidate build from native-app.\n")
        code, err = self.run_main("notes", "--build", "20261124.1015", "--text-file", path)
        self.assertEqual(code, 0, err)
        self.assertEqual(Stand.seen[-1]["body"]["data"]["attributes"]["whatsNew"], "Candidate build from native-app.")
        with self.assertRaises(SystemExit):
            self.run_main("notes", "--build", "1.1")

    def test_missing_settings_are_named(self):
        os.environ.pop("CRUX_BUNDLE_ID")
        code, err = self.run_main("prepare", "--out", self.out)
        self.assertEqual(code, 1)
        self.assertIn("Missing CRUX_BUNDLE_ID", err)


if __name__ == "__main__":
    unittest.main()
