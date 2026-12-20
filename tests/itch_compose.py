"""Exercise Nakama provider association against an isolated, synthetic itch profile service."""
import os
from pathlib import Path
import secrets
import shutil
import subprocess
import tempfile
import tomllib

import nakama_compose as api

ROOT = Path(__file__).resolve().parents[1]
# This fixture is compiled into a disposable image only. The regular module always uses HTTPS.
FIXTURE = '''
func fixtureURL() string {
    return httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter,r *http.Request){
        switch r.Header.Get("Authorization"){
        case "Bearer first","Bearer rotated": io.WriteString(w, `{"user":{"id":421,"username":"LinkedPlayer"}}`)
        case "Bearer other": io.WriteString(w, `{"user":{"id":422,"username":"NewHero","display_name":"Other"}}`)
        default: w.WriteHeader(http.StatusUnauthorized)
        }
    })).URL
}
'''


def verify():
    def payload(ticket):
        return {"provider": "itchio", "payload": {"access_token": ticket}}

    def authenticate(ticket, reject=False):
        result = api.call("account/authenticate?create=true",
                          dict(payload(ticket), vars={"bas7": api.VERSION}), reject=reject)
        if result:
            return "Bearer " + result["token"]

    def account(token):
        return api.call("account", {}, token, "GET")["user"]["id"]

    uid, email = api.login("one@example.invalid")
    _, second = api.login("two@example.invalid")
    api.rpc(email, "rename", displayName="Persisted")
    run_id = api.rpc(email, "join", dungeon="dungeon_01")["state"]["runId"]
    api.call("account/link", payload("first"), email)
    linked = authenticate("rotated")
    assert account(linked) == uid
    assert api.rpc(linked, "profile")["activeRun"] == run_id
    assert api.rpc(linked, "profile")["profile"]["display_name"] == "Persisted"
    authenticate("expired", reject=True)
    token = authenticate("other")
    other = account(token)
    assert api.call("account", {}, token, "GET")["user"]["username"] == "NewHero"
    party = api.rpc(token, "join", dungeon="dungeon_01")["state"]["players"]
    assert any(p["userId"] == other and p["username"] == "NewHero" for p in party)
    assert other != uid and other == account(authenticate("other"))
    api.call("account/link", payload("first"), second, reject=409)
    assert account(authenticate("first")) == uid
    print("OK - itch.io fixture: link, rotated token, relaunch, collision, expired token")


def verify_local_export():
    folder = ROOT / "builds" / "itch-local"
    with (folder / ".itch.toml").open("rb") as stream:
        play, link = tomllib.load(stream)["actions"]
    assert play["args"] == ["--", "--bas7-local", "--itch-auto"]
    assert link["args"] == ["--", "--bas7-local", "--itch-link"]
    assert play["path"] == link["path"] == "BladesAndSorcery.exe"
    log = folder.parent / "itch-startup.log"
    env = dict(os.environ, ITCHIO_API_KEY="rotated", BAS7_NAKAMA_PORT="17350")
    env.pop("BAS7_NAKAMA_LOCAL", None)
    subprocess.run([folder / play["path"], "--headless", "--quit-after", "600",
                    "--log-file", log, *play["args"]], cwd=folder, env=env,
                   timeout=30, check=True)
    output = log.read_text(encoding="utf-8")
    assert "lobby ouvert" in output and "ERROR:" not in output and "rotated" not in output
    print("OK - exported game entered the lobby using the local manifest")


def run():
    assert os.getenv("BAS7_NAKAMA_LOCAL") == "1"
    with tempfile.TemporaryDirectory() as work:
        root = Path(work)
        for file in ("Dockerfile", ".dockerignore"):
            shutil.copy(ROOT / file, root)
        for directory in ("server", "models"):
            shutil.copytree(ROOT / directory, root / directory)
        main = root / "server/main.go"
        source = main.read_text(encoding="utf-8")
        assert '"https://api.itch.io/profile"' in source
        source = source.replace('"https://api.itch.io/profile"', 'fixtureURL()')
        main.write_text(source.replace('"net/http"', '"net/http";"net/http/httptest"') + FIXTURE,
                        encoding="utf-8")
        compose = (ROOT / "docker-compose.yml").read_text(encoding="utf-8")
        compose = compose.replace("volumes:\n            - data:/var/lib/postgresql",
                                  "tmpfs:\n            - /var/lib/postgresql")
        (root / "docker-compose.yml").write_text(compose.split("\nvolumes:")[0], encoding="utf-8")
        name = "bas7-itch-" + secrets.token_hex(4)
        cmd = ["docker", "compose", "-p", name, "-f", "docker-compose.yml"]
        env = dict(os.environ, BAS7_NAKAMA_PORT="17350", BAS7_NAKAMA_CONSOLE_PORT="17352")
        api.BASE = "http://127.0.0.1:17350/v2/"
        try:
            subprocess.run(cmd + ["up", "--build", "-d", "--wait"], cwd=root, env=env, check=True)
            verify()
            if os.getenv("BAS7_TEST_ITCH_EXPORT") == "1":
                verify_local_export()
        finally:
            subprocess.run(cmd + ["down", "--rmi", "local"], cwd=root, env=env, check=True)


if __name__ == "__main__":
    run()
