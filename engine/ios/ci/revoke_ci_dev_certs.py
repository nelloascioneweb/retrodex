#!/usr/bin/env python3
"""Revoke the Apple Development certificates made by earlier CI runs.

Every TestFlight run signs on a fresh macOS runner, so Xcode (automatic
signing with the API key) creates a new development certificate each time
and its private key is lost when the runner ends. Apple allows only a few,
so after some builds signing stops with "maximum number of certificates".
Only certificates created through the API ("Created via API") are revoked:
certificates made in Xcode on a Mac are never touched.
"""
import json, os, sys, time, urllib.request
import jwt  # PyJWT

key_id, issuer = os.environ["ASC_KEY_ID"], os.environ["ASC_ISSUER_ID"]
with open(os.environ["ASC_KEY_PATH"]) as f:
    private_key = f.read()
token = jwt.encode({"iss": issuer, "iat": int(time.time()), "exp": int(time.time()) + 600,
                    "aud": "appstoreconnect-v1"}, private_key, algorithm="ES256",
                   headers={"kid": key_id, "typ": "JWT"})

def call(method, path):
    req = urllib.request.Request("https://api.appstoreconnect.apple.com" + path, method=method,
                                 headers={"Authorization": "Bearer " + token})
    with urllib.request.urlopen(req) as r:
        body = r.read()
        return json.loads(body) if body else None

certs = call("GET", "/v1/certificates?limit=200")["data"]
revoked = 0
for c in certs:
    a = c["attributes"]
    label = f'{a.get("certificateType")} | {a.get("name")} | {a.get("displayName")} | expires {a.get("expirationDate")}'
    is_dev = a.get("certificateType") in ("DEVELOPMENT", "IOS_DEVELOPMENT")
    via_api = "Created via API" in f'{a.get("name")} {a.get("displayName")}'
    if is_dev and via_api:
        call("DELETE", "/v1/certificates/" + c["id"])
        revoked += 1
        print("revoked:", label)
    else:
        print("kept:   ", label)
print(f"{revoked} CI development certificate(s) revoked")
