"""Wait until the public Nakama server accepts the client's protocol."""

import base64
import json
import os
from pathlib import Path
import re
import sys
import time
from urllib import error, request

URL = "https://nakama.techops.tf/v2/account/authenticate?create=true"


class NoRedirect(request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def check_server(url, key, version):
    basic = base64.b64encode((key + ":").encode()).decode()
    body = json.dumps({
        "provider": "itchio",
        "payload": {"access_token": "bas7-release-readiness-invalid-token"},
        "vars": {"bas7": version},
    }).encode()
    req = request.Request(url, body, headers={
        "Authorization": "Basic " + basic,
        "Content-Type": "application/json",
    })
    try:
        with request.build_opener(NoRedirect).open(req, timeout=15):
            raise RuntimeError("Nakama accepted the invalid readiness credential.")
    except error.HTTPError as exc:
        try:
            response = json.loads(exc.read(65536))
        except (ValueError, UnicodeDecodeError):
            response = {}
        finally:
            exc.close()
        if not isinstance(response, dict):
            response = {}
        code = response.get("code")
        if exc.code == 401 and code == 16:
            if response.get("message") == "Invalid itch.io credential":
                return True
            if response.get("message") == "Server key invalid":
                raise RuntimeError("Nakama rejected the configured client key.") from None
        print(f"Nakama is not ready (HTTP {exc.code}, code {code if isinstance(code, int) else 'unknown'}).", flush=True)
    except (error.URLError, TimeoutError, OSError):
        print("Nakama is not reachable yet.", flush=True)
    return False


def main():
    key = os.environ.get("NAKAMA_SERVER_KEY", "")
    if not re.fullmatch(r"[a-zA-Z0-9._+/=-]+", key):
        raise RuntimeError("Missing or invalid Nakama client key.")
    source = Path("network/nakama_api.gd").read_text(encoding="utf-8")
    match = re.search(r'^const PROTOCOL := "(bas7-v3\.\d+)"$', source, re.MULTILINE)
    if not match:
        raise RuntimeError("Cannot determine the client protocol.")
    version = match.group(1)
    deadline = time.monotonic() + 600
    while time.monotonic() < deadline:
        if check_server(URL, key, version):
            print(f"Nakama accepts {version}.", flush=True)
            return
        time.sleep(10)
    raise RuntimeError(f"Nakama did not accept {version} within 10 minutes.")


if __name__ == "__main__":
    try:
        main()
    except RuntimeError as exc:
        sys.exit(str(exc))
