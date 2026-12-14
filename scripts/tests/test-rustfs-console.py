#!/usr/bin/env python3
"""Credentialed, non-destructive RustFS console STS regression probe.

Reads runtime keys locally; never prints keys, signatures or STS credentials.
Run on devbox: python3 -B scripts/tests/test-rustfs-console.py
"""
from datetime import datetime, timezone
import hashlib
import hmac
import http.client
from pathlib import Path
import unittest
from urllib.parse import urlencode
import xml.etree.ElementTree as ET

HOST = "s3-admin.byte.gkzhb.top"
BODY = urlencode({"Action": "AssumeRole", "Version": "2011-06-15", "DurationSeconds": "3600"}).encode()


def signed_headers(method="POST", path="/", body=BODY, service="sts", credentials=None):
    values = {}
    for line in (Path.home() / ".local/share/itsaplan/secrets.env").read_text().splitlines():
        key, separator, value = line.partition("=")
        if separator and key in ("RUSTFS_ACCESS_KEY", "RUSTFS_SECRET_KEY"):
            values[key] = value.strip().strip("\"'")
    access, secret = values["RUSTFS_ACCESS_KEY"], values["RUSTFS_SECRET_KEY"]
    if credentials is not None:
        access, secret = credentials["AccessKeyId"], credentials["SecretAccessKey"]
    now = datetime.now(timezone.utc)
    date, timestamp = now.strftime("%Y%m%d"), now.strftime("%Y%m%dT%H%M%SZ")
    headers = {"host": HOST, "x-amz-date": timestamp,
               "x-amz-content-sha256": hashlib.sha256(body).hexdigest()}
    if body:
        headers["content-type"] = "application/x-www-form-urlencoded"
    if credentials is not None:
        headers["x-amz-security-token"] = credentials["SessionToken"]
    names = ";".join(sorted(headers))
    canonical = "\n".join([method, path, "", "".join(f"{k}:{headers[k]}\n" for k in sorted(headers)),
                           names, headers["x-amz-content-sha256"]])
    scope = f"{date}/us-east-1/{service}/aws4_request"
    string = "\n".join(["AWS4-HMAC-SHA256", timestamp, scope, hashlib.sha256(canonical.encode()).hexdigest()])
    signing_key = ("AWS4" + secret).encode()
    for part in (date, "us-east-1", service, "aws4_request"):
        signing_key = hmac.new(signing_key, part.encode(), hashlib.sha256).digest()
    signature = hmac.new(signing_key, string.encode(), hashlib.sha256).hexdigest()
    headers["authorization"] = f"AWS4-HMAC-SHA256 Credential={access}/{scope}, SignedHeaders={names}, Signature={signature}"
    return headers


def request(method, path, headers=None, body=None, direct=False):
    connection = (http.client.HTTPConnection("127.0.0.1", 19011, timeout=10) if direct
                  else http.client.HTTPSConnection(HOST, timeout=10))
    connection.request(method, path, body=body, headers=headers or {"Host": HOST})
    response = connection.getresponse()
    result = response.status, response.headers, response.read()
    connection.close()
    return result


def error_summary(body):
    """Return only public error fields; never leak a successful STS response."""
    try:
        root = ET.fromstring(body)
        return "; ".join(node.text or "" for node in root.iter()
                         if node.tag.rsplit("}", 1)[-1] in ("Code", "Message")) or "no error fields"
    except ET.ParseError:
        return "non-XML response"


class ConsoleTests(unittest.TestCase):
    def test_signed_sts_login_post_not_redirected(self):
        status, _, body = request("POST", "/", signed_headers(), BODY)
        self.assertEqual(status, 200, f"STS POST returned {status}: {error_summary(body)}")
        root = ET.fromstring(body)
        fields = {node.tag.rsplit("}", 1)[-1] for node in root.iter()}
        self.assertTrue({"Credentials", "AccessKeyId", "SecretAccessKey", "SessionToken"} <= fields)

    def test_signed_bucket_list_get_not_redirected(self):
        status, _, body = request("GET", "/", signed_headers("GET", body=b"", service="s3"))
        self.assertEqual(status, 200, f"Signed GET returned {status}: {error_summary(body)}")
        self.assertTrue(ET.fromstring(body).tag.endswith("ListAllMyBucketsResult"))

    def test_post_login_temporary_credentials_list_buckets(self):
        status, _, body = request("POST", "/", signed_headers(), BODY)
        self.assertEqual(status, 200, "STS login failed; credential response not shown")
        credentials = {node.tag.rsplit("}", 1)[-1]: node.text for node in ET.fromstring(body).iter()
                       if node.tag.rsplit("}", 1)[-1] in ("AccessKeyId", "SecretAccessKey", "SessionToken")}
        status, _, body = request("GET", "/", signed_headers("GET", body=b"", service="s3", credentials=credentials))
        self.assertEqual(status, 200, f"Post-login signed GET returned {status}: {error_summary(body)}")
        self.assertTrue(ET.fromstring(body).tag.endswith("ListAllMyBucketsResult"))

    def test_invalid_signature_is_not_redirected_or_authenticated(self):
        headers = signed_headers("GET", body=b"", service="s3")
        headers["authorization"] = headers["authorization"].split("Signature=")[0] + "Signature=" + "0" * 64
        status, _, _ = request("GET", "/", headers)
        self.assertEqual(status, 403)

    def test_presigned_query_is_not_redirected(self):
        status, _, _ = request("GET", "/?X-Amz-Algorithm=AWS4-HMAC-SHA256&X-Amz-Signature=invalid")
        self.assertIn(status, (400, 403))

    def test_browser_root_get_redirects_to_console(self):
        status, headers, _ = request("GET", "/")
        self.assertEqual(status, 302)
        self.assertTrue(headers["Location"].endswith("/rustfs/console/"))

    def test_console_login_page_available(self):
        status, _, body = request("GET", "/rustfs/console/auth/login/")
        self.assertEqual(status, 200)
        self.assertIn(b"<html", body.lower())


if __name__ == "__main__":
    import sys
    if "--diagnose" in sys.argv:
        headers = signed_headers()
        status, _, body = request("POST", "/", headers, BODY, direct=True)
        print("Direct backend signed STS POST:", status, error_summary(body))
        status, response_headers, body = request("POST", "/", headers, BODY)
        print("Proxy signed STS POST:", status, error_summary(body))
        if status == 302:
            # Browser's 302 converts POST to GET, dropping Content-Type and body.
            follow = {k: v for k, v in headers.items() if k != "content-type"}
            status, _, body = request("GET", "/rustfs/console/", follow)
            print("302 browser-style follow:", status, error_summary(body))
            assert b"missing signed header: content-type" in body
            print("REPRODUCED exact user symptom without exposing credentials")
    else:
        unittest.main()
