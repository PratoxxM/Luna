#!/usr/bin/env python3
"""App Store Connect helper for Luna tvOS TestFlight CI (stdlib-only)."""

from __future__ import annotations

import argparse
import base64
import json
import os
import pathlib
import re
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

ASC_API_BASE = "https://api.appstoreconnect.apple.com/v1"


def b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def _read_asn1_len(buf: bytes, pos: int) -> tuple[int, int]:
    if pos >= len(buf):
        raise ValueError("Truncated DER signature length")
    first = buf[pos]
    pos += 1
    if first < 0x80:
        return first, pos
    nbytes = first & 0x7F
    if nbytes == 0 or pos + nbytes > len(buf):
        raise ValueError("Invalid DER signature length encoding")
    length = int.from_bytes(buf[pos : pos + nbytes], "big")
    return length, pos + nbytes


def der_ecdsa_to_raw_rs(der_sig: bytes, part_len: int = 32) -> bytes:
    """Convert ASN.1 DER ECDSA signature to IEEE P1363 raw r || s."""
    pos = 0
    if pos >= len(der_sig) or der_sig[pos] != 0x30:
        raise ValueError("Expected ASN.1 SEQUENCE in ECDSA signature")
    seq_len, pos = _read_asn1_len(der_sig, pos + 1)
    seq_end = pos + seq_len
    if seq_end != len(der_sig):
        raise ValueError("Unexpected trailing bytes in DER ECDSA signature")

    parts = []
    for _ in range(2):
        if pos >= seq_end or der_sig[pos] != 0x02:
            raise ValueError("Expected ASN.1 INTEGER in ECDSA signature")
        int_len, pos = _read_asn1_len(der_sig, pos + 1)
        if pos + int_len > seq_end or int_len == 0:
            raise ValueError("Invalid ASN.1 INTEGER length in ECDSA signature")
        val = der_sig[pos : pos + int_len]
        pos += int_len
        val = val.lstrip(b"\x00")
        if len(val) > part_len:
            raise ValueError(f"ECDSA integer exceeds {part_len} bytes")
        parts.append(val.rjust(part_len, b"\x00"))

    if pos != seq_end:
        raise ValueError("Unexpected extra elements in DER ECDSA signature")
    return parts[0] + parts[1]


def build_jwt(key_id: str, issuer_id: str, p8_path: str) -> str:
    """Create a short-lived ES256 App Store Connect JWT using openssl CLI."""
    now = int(time.time())
    header = {"alg": "ES256", "kid": key_id, "typ": "JWT"}
    payload = {
        "iss": issuer_id,
        "iat": now,
        "exp": now + 900,
        "aud": "appstoreconnect-v1",
    }
    signing_input = (
        f"{b64url(json.dumps(header, separators=(',', ':')).encode('utf-8'))}."
        f"{b64url(json.dumps(payload, separators=(',', ':')).encode('utf-8'))}"
    )
    proc = subprocess.run(
        ["openssl", "dgst", "-sha256", "-sign", p8_path],
        input=signing_input.encode("ascii"),
        capture_output=True,
        check=False,
    )
    if proc.returncode != 0:
        detail = proc.stderr.decode("utf-8", errors="replace").strip()
        raise RuntimeError(f"openssl failed to sign JWT: {detail}")
    raw_sig = der_ecdsa_to_raw_rs(proc.stdout, part_len=32)
    return f"{signing_input}.{b64url(raw_sig)}"


def normalize_serial(raw: str) -> str:
    cleaned = raw.strip()
    if cleaned.lower().startswith("serial="):
        cleaned = cleaned[7:]
    cleaned = re.sub(r"[\s:]+", "", cleaned).upper().lstrip("0")
    return cleaned or "0"


def extract_p12_serial(p12_path: str, password_env: str) -> str:
    if password_env not in os.environ:
        raise RuntimeError(f"Password environment variable '{password_env}' is not set")
    pkcs = subprocess.run(
        [
            "openssl",
            "pkcs12",
            "-in",
            p12_path,
            "-passin",
            f"env:{password_env}",
            "-clcerts",
            "-nokeys",
        ],
        capture_output=True,
        check=False,
    )
    if pkcs.returncode != 0:
        detail = pkcs.stderr.decode("utf-8", errors="replace").strip()
        raise RuntimeError(f"Failed to read leaf certificate from .p12: {detail}")
    x509 = subprocess.run(
        ["openssl", "x509", "-noout", "-serial"],
        input=pkcs.stdout,
        capture_output=True,
        check=False,
    )
    if x509.returncode != 0:
        detail = x509.stderr.decode("utf-8", errors="replace").strip()
        raise RuntimeError(f"Failed to extract serial number from certificate: {detail}")
    return normalize_serial(x509.stdout.decode("utf-8", errors="replace"))


class ASCClient:
    def __init__(self, token: str) -> None:
        self._token = token

    def request(
        self,
        method: str,
        path_or_url: str,
        params: dict[str, str] | None = None,
        body: dict | None = None,
    ) -> dict:
        if path_or_url.startswith("https://"):
            url = path_or_url
        else:
            url = f"{ASC_API_BASE}{path_or_url}"
            if params:
                url = f"{url}?{urllib.parse.urlencode(params)}"
        data = None
        headers = {
            "Authorization": f"Bearer {self._token}",
            "Accept": "application/json",
        }
        if body is not None:
            data = json.dumps(body).encode("utf-8")
            headers["Content-Type"] = "application/json"
        req = urllib.request.Request(url, data=data, headers=headers, method=method)
        try:
            with urllib.request.urlopen(req, timeout=30) as resp:
                raw = resp.read()
                return json.loads(raw.decode("utf-8")) if raw else {}
        except urllib.error.HTTPError as exc:
            err_body = exc.read().decode("utf-8", errors="replace")
            try:
                parsed = json.loads(err_body)
                msgs = [
                    f"{e.get('title', 'Error')}: {e.get('detail', '')}".strip(": ")
                    for e in parsed.get("errors", [])
                ]
                summary = "; ".join(msgs) if msgs else err_body[:400]
            except Exception:
                summary = err_body[:400]
            raise RuntimeError(
                f"App Store Connect API {method} {path_or_url} failed (HTTP {exc.code}): {summary}"
            ) from exc

    def list_all(self, path: str, params: dict[str, str] | None = None) -> list[dict]:
        items: list[dict] = []
        resp = self.request("GET", path, params=params)
        while True:
            items.extend(resp.get("data", []))
            next_url = (resp.get("links") or {}).get("next")
            if not next_url:
                break
            resp = self.request("GET", next_url)
        return items


def _find_bundle_id_resource(client: ASCClient, bundle_id: str) -> dict:
    matches = [
        item
        for item in client.list_all(
            "/bundleIds", {"filter[identifier]": bundle_id, "limit": "200"}
        )
        if (item.get("attributes") or {}).get("identifier") == bundle_id
    ]
    if not matches:
        raise RuntimeError(
            f"Bundle ID '{bundle_id}' was not found in App Store Connect / Apple Developer. "
            "Register the explicit App ID under Certificates, Identifiers & Profiles first."
        )
    matches.sort(
        key=lambda x: {"UNIVERSAL": 0, "IOS": 1}.get(
            (x.get("attributes") or {}).get("platform", ""), 2
        )
    )
    return matches[0]


def _find_certificate_resource(client: ASCClient, target_serial: str) -> dict:
    try:
        certs = client.list_all(
            "/certificates",
            {"filter[certificateType]": "DISTRIBUTION,IOS_DISTRIBUTION", "limit": "200"},
        )
    except RuntimeError:
        certs = []
    if not certs:
        certs = client.list_all("/certificates", {"limit": "200"})
    for cert in certs:
        serial = normalize_serial((cert.get("attributes") or {}).get("serialNumber", ""))
        if serial == target_serial:
            return cert
    raise RuntimeError(
        f"Apple Distribution certificate with serial '{target_serial}' was not found in App Store Connect. "
        "Ensure the .p12 matches an active Apple Distribution certificate in the same Team."
    )


def _find_or_create_profile(
    client: ASCClient,
    bundle_res: dict,
    cert_res: dict,
    serial: str,
    platform: str = "tvos",
) -> dict:
    bundle_res_id = bundle_res["id"]
    cert_res_id = cert_res["id"]
    profile_type = "IOS_APP_STORE" if platform == "ios" else "TVOS_APP_STORE"
    label = "iOS" if platform == "ios" else "tvOS"
    profiles = client.list_all(
        "/profiles",
        {
            "filter[profileType]": profile_type,
            "include": "bundleId,certificates",
            "limit": "200",
        },
    )
    for prof in profiles:
        attrs = prof.get("attributes") or {}
        if attrs.get("profileState") != "ACTIVE":
            continue
        rels = prof.get("relationships") or {}
        p_bundle = ((rels.get("bundleId") or {}).get("data") or {}).get("id")
        p_certs = {c.get("id") for c in ((rels.get("certificates") or {}).get("data") or [])}
        if p_bundle == bundle_res_id and cert_res_id in p_certs:
            return prof

    profile_name = f"Luna {label} App Store CI {serial[-6:]}"
    for prof in profiles:
        if (prof.get("attributes") or {}).get("name") == profile_name:
            client.request("DELETE", f"/profiles/{prof['id']}")

    payload = {
        "data": {
            "type": "profiles",
            "attributes": {
                "name": profile_name,
                "profileType": profile_type,
            },
            "relationships": {
                "bundleId": {"data": {"type": "bundleIds", "id": bundle_res_id}},
                "certificates": {"data": [{"type": "certificates", "id": cert_res_id}]},
            },
        }
    }
    created = client.request("POST", "/profiles", body=payload)
    prof = created.get("data")
    if not prof:
        raise RuntimeError("POST /v1/profiles returned no profile data")
    return prof


def _find_apple_app_id(client: ASCClient, bundle_id: str) -> str:
    apps = client.list_all("/apps", {"filter[bundleId]": bundle_id, "limit": "50"})
    for app in apps:
        if (app.get("attributes") or {}).get("bundleId") == bundle_id:
            return str(app["id"])
    raise RuntimeError(
        f"No App Store Connect app record found for bundle ID '{bundle_id}'. "
        "Create the tvOS app in App Store Connect before running TestFlight upload."
    )


def _write_github_output(path: str | None, pairs: dict[str, str]) -> None:
    if not path:
        return
    with open(path, "a", encoding="utf-8") as fh:
        for key, value in pairs.items():
            fh.write(f"{key}={value}\n")


def cmd_sync_profile(args: argparse.Namespace) -> int:
    serial = extract_p12_serial(args.p12_path, args.p12_password_env)
    token = build_jwt(args.key_id, args.issuer_id, args.p8_path)
    client = ASCClient(token)

    bundle_res = _find_bundle_id_resource(client, args.bundle_id)
    cert_res = _find_certificate_resource(client, serial)
    prof = _find_or_create_profile(client, bundle_res, cert_res, serial, platform=args.platform)
    apple_app_id = _find_apple_app_id(client, args.bundle_id)
    profile_type = "IOS_APP_STORE" if args.platform == "ios" else "TVOS_APP_STORE"

    attrs = prof.get("attributes") or {}
    profile_uuid = str(attrs.get("uuid") or "").strip()
    profile_name = str(attrs.get("name") or "").strip()
    profile_b64 = str(attrs.get("profileContent") or "").strip()
    if not profile_uuid or not profile_b64:
        raise RuntimeError("Resolved provisioning profile is missing uuid or profileContent")

    profiles_dir = pathlib.Path(args.profiles_dir).expanduser()
    profiles_dir.mkdir(parents=True, exist_ok=True)
    out_file = profiles_dir / f"{profile_uuid}.mobileprovision"
    out_file.write_bytes(base64.b64decode(profile_b64))
    os.chmod(out_file, 0o644)

    _write_github_output(
        args.github_output,
        {
            "profile_uuid": profile_uuid,
            "profile_name": profile_name,
            "apple_app_id": apple_app_id,
        },
    )
    print(
        f"Synced {profile_type} profile '{profile_name}' ({profile_uuid}) "
        f"for bundle '{args.bundle_id}' (Apple ID {apple_app_id})"
    )
    return 0


def patch_project_spec_text(
    src_text: str,
    bundle_id: str,
    team_id: str,
    profile_uuid: str,
    target_name: str = "Luna",
) -> str:
    """Patch only targets.<target_name>.settings.base signing fields for TestFlight CI."""
    lines = src_text.splitlines(keepends=True)
    in_targets = False
    in_target = False
    in_settings = False
    in_base = False
    base_found = False
    target_re = re.compile(rf"^  {re.escape(target_name)}:\s*$")

    replacements = {
        "PRODUCT_BUNDLE_IDENTIFIER": f'        PRODUCT_BUNDLE_IDENTIFIER: {bundle_id}\n',
        "CODE_SIGN_STYLE": "        CODE_SIGN_STYLE: Manual\n",
        "CODE_SIGNING_REQUIRED": '        CODE_SIGNING_REQUIRED: "YES"\n',
        "CODE_SIGNING_ALLOWED": '        CODE_SIGNING_ALLOWED: "YES"\n',
        "CODE_SIGN_IDENTITY": '        CODE_SIGN_IDENTITY: "Apple Distribution"\n',
    }
    optional_keys = {
        "DEVELOPMENT_TEAM": f'        DEVELOPMENT_TEAM: "{team_id}"\n',
        "PROVISIONING_PROFILE_SPECIFIER": f'        PROVISIONING_PROFILE_SPECIFIER: "{profile_uuid}"\n',
    }
    replaced_counts = {k: 0 for k in replacements}
    optional_seen = {k: False for k in optional_keys}

    out: list[str] = []
    for line in lines:
        stripped = line.strip()
        indent = len(line) - len(line.lstrip(" "))

        if in_base:
            if stripped and indent < 8:
                for opt_key, opt_line in optional_keys.items():
                    if not optional_seen[opt_key]:
                        out.append(opt_line)
                        optional_seen[opt_key] = True
                in_base = False
                in_settings = False
                if indent <= 2:
                    in_target = False
                if indent == 0:
                    in_targets = False
            else:
                m_key = re.match(r"^        ([A-Z0-9_]+):", line)
                if m_key:
                    key = m_key.group(1)
                    if key in replacements:
                        out.append(replacements[key])
                        replaced_counts[key] += 1
                        continue
                    if key in optional_keys:
                        out.append(optional_keys[key])
                        optional_seen[key] = True
                        continue
                out.append(line)
                continue

        if not in_targets:
            if re.match(r"^targets:\s*$", line):
                in_targets = True
        elif not in_target:
            if stripped and indent == 0:
                in_targets = False
            elif target_re.match(line):
                in_target = True
        elif not in_settings:
            if stripped and indent <= 2:
                in_target = False
                if indent == 0:
                    in_targets = False
            elif re.match(r"^    settings:\s*$", line):
                in_settings = True
        elif not in_base:
            if stripped and indent <= 4:
                in_settings = False
                if indent <= 2:
                    in_target = False
                if indent == 0:
                    in_targets = False
            elif re.match(r"^      base:\s*$", line):
                in_base = True
                base_found = True

        out.append(line)

    if in_base:
        for opt_key, opt_line in optional_keys.items():
            if not optional_seen[opt_key]:
                out.append(opt_line)
                optional_seen[opt_key] = True

    if not base_found:
        raise RuntimeError(f"Could not locate targets.{target_name}.settings.base block in project spec")
    bad = {k: v for k, v in replaced_counts.items() if v != 1}
    if bad:
        raise RuntimeError(f"Expected exactly 1 replacement per signing key, got: {bad}")
    return "".join(out)


def cmd_patch_project_spec(args: argparse.Namespace) -> int:
    src = pathlib.Path(args.input).read_text(encoding="utf-8")
    patched = patch_project_spec_text(
        src,
        bundle_id=args.bundle_id,
        team_id=args.team_id,
        profile_uuid=args.profile_uuid,
        target_name=args.target,
    )
    out_path = pathlib.Path(args.output)
    out_path.write_text(patched, encoding="utf-8")
    os.chmod(out_path, 0o644)
    print(f"Wrote TestFlight XcodeGen spec to {out_path} ({args.target} target only)")
    return 0


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)

    p_sync = sub.add_parser("sync-profile", help="Sync App Store profile and resolve Apple App ID")
    p_sync.add_argument("--platform", choices=("tvos", "ios"), default="tvos")
    p_sync.add_argument("--bundle-id", required=True)
    p_sync.add_argument("--p12-path", required=True)
    p_sync.add_argument("--p12-password-env", required=True)
    p_sync.add_argument("--key-id", required=True)
    p_sync.add_argument("--issuer-id", required=True)
    p_sync.add_argument("--p8-path", required=True)
    p_sync.add_argument(
        "--profiles-dir",
        default="~/Library/MobileDevice/Provisioning Profiles",
    )
    p_sync.add_argument("--github-output", default=os.environ.get("GITHUB_OUTPUT"))
    p_sync.set_defaults(func=cmd_sync_profile)

    p_patch = sub.add_parser("patch-project-spec", help="Generate temporary signed XcodeGen spec")
    p_patch.add_argument("--input", required=True)
    p_patch.add_argument("--output", required=True)
    p_patch.add_argument("--target", default="Luna")
    p_patch.add_argument("--bundle-id", required=True)
    p_patch.add_argument("--team-id", required=True)
    p_patch.add_argument("--profile-uuid", required=True)
    p_patch.set_defaults(func=cmd_patch_project_spec)

    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    try:
        return args.func(args)
    except Exception as exc:
        print(f"::error::{exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
