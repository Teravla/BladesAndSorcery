"""Exercise Nakama provider association against an isolated, synthetic itch profile service."""
import importlib.util
import json
import os
from pathlib import Path
import secrets
import shutil
import subprocess
import tempfile
import tomllib

import nakama_compose as api

ROOT = Path(__file__).resolve().parents[1]
# This fixture is compiled into a disposable Compose volume only.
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

    mismatch = dict(payload("first"), vars={"bas7": "outdated"})
    req = api.request.Request(
        api.BASE + "account/authenticate?create=true",
        json.dumps(mismatch).encode(),
        headers={"Authorization": api.BASIC, "Content-Type": "application/json"},
    )
    try:
        api.request.urlopen(req, timeout=10)
        raise AssertionError("Mismatched protocol was accepted")
    except api.error.HTTPError as exc:
        assert exc.code == 400
        response = json.load(exc)
        assert response["code"] == 9
        assert response["message"] == "Mettez à jour le client Blades & Sorcery."

    spec = importlib.util.spec_from_file_location("wait_nakama", ROOT / ".github/scripts/wait_nakama.py")
    gate = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(gate)
    url = api.BASE + "account/authenticate?create=true"
    assert gate.check_server(url, "defaultkey", api.VERSION)
    assert not gate.check_server(url, "defaultkey", "outdated")

    uid, email = api.login("one@example.invalid")
    _, second = api.login("two@example.invalid")
    original = api.call("account", {}, email, "GET")["user"]["username"]
    api.call("account", {"username": "Changed"}, email, "PUT", reject=403)
    api.call("account", {"display_name": "Changed"}, email, "PUT", reject=403)
    api.call("rpc/bas7?unwrap=true", dict(version=api.VERSION, type="rename", displayName="Changed"), email, reject=400)
    run_id = api.rpc(email, "join", dungeon="dungeon_01")["state"]["runId"]
    api.call("account/link", payload("first"), email)
    linked = authenticate("rotated")
    assert account(linked) == uid
    assert api.rpc(linked, "profile")["activeRun"] == run_id
    assert api.call("account", {}, linked, "GET")["user"]["username"] == original
    authenticate("expired", reject=True)
    token = authenticate("other")
    other = account(token)
    assert api.call("account", {}, token, "GET")["user"]["username"] == "NewHero"
    state = api.rpc(token, "join", dungeon="dungeon_01")["state"]
    assert any(p["userId"] == other and p["username"] == "NewHero" for p in state["players"])
    api.rpc(linked, "leave", runId=run_id, revision=state["revision"])
    state = api.rpc(token, "poll", runId=run_id)["state"]
    fight = api.rpc(token, "start_solo", runId=run_id, revision=state["revision"])["state"]
    if fight["phase"] == "combat":
        fight = api.rpc(token, "attack", runId=run_id, revision=fight["revision"],
                        target=fight["enemies"][0]["id"])["state"]
    assert any("NewHero" in line for line in fight["log"])
    assert all("ADVENTURER" not in line for line in fight["log"])
    assert other != uid and other == account(authenticate("other"))
    api.call("account/link", payload("first"), second, reject=409)
    assert account(authenticate("first")) == uid
    print("OK - itch.io fixture: link, rotated token, relaunch, collision, expired token")


def verify_kill_wallet():
    players = dict(api.login(secrets.token_hex(8) + "@example.invalid") for _ in range(4))
    state = None
    for token in players.values():
        state = api.rpc(token, "join", dungeon="dungeon_01")["state"]
    run_id = state["runId"]
    for token in players.values():
        state = api.rpc(token, "ready", runId=run_id, revision=state["revision"])["state"]
    for _ in range(100):
        if any(sum(player["kills"].values()) for player in state["players"]):
            break
        assert state["phase"] == "combat", (state["phase"], state.get("endReason"))
        target = next(enemy["id"] for enemy in state["enemies"] if enemy["hp"] > 0)
        actor = state["currentTurn"][2:]
        state = api.rpc(players[actor], "attack", runId=run_id,
                        revision=state["revision"], target=target)["state"]
    assert any(sum(player["kills"].values()) for player in state["players"])
    expected = {player["userId"]: player["kills"] for player in state["players"]}
    for player in state["players"]:
        if state["phase"] == "ended":
            break
        if not player["dead"]:
            state = api.rpc(players[player["userId"]], "escape", runId=run_id,
                            revision=state["revision"])["state"]
    assert state["phase"] == "ended"
    for uid, token in players.items():
        profile = api.rpc(token, "profile")["profile"]
        wallet = json.loads(api.call("account", {}, token, "GET")["wallet"])
        assert profile["kills"] == expected[uid]
        assert {k[6:]: v for k, v in wallet.items() if k.startswith("kills:")} == expected[uid]
    print("OK - per-player enemy kills saved in Nakama wallets")


def verify_local_export():
    folder = ROOT / "builds" / "itch-local"
    with (folder / ".itch.toml").open("rb") as stream:
        (play,) = tomllib.load(stream)["actions"]
    assert play["args"] == ["--", "--bas7-local", "--itch-auto"]
    assert play["path"] == "BladesAndSorcery.exe"
    log = folder.parent / "itch-startup.log"
    env = dict(os.environ, ITCHIO_API_KEY="rotated", BAS7_NAKAMA_PORT="17350")
    env.pop("BAS7_NAKAMA_LOCAL", None)
    subprocess.run([folder / play["path"], "--headless", "--quit-after", "600",
                    "--log-file", log, *play["args"]], cwd=folder, env=env,
                   timeout=30, check=True)
    output = log.read_text(encoding="utf-8")
    assert "accueil affiché" in output and "ERROR:" not in output and "rotated" not in output
    print("OK - exported game reached the home screen using the local manifest")


def run():
    assert os.getenv("BAS7_NAKAMA_LOCAL") == "1"
    with tempfile.TemporaryDirectory() as work:
        root = Path(work)
        shutil.copy(ROOT / "docker-compose.yml", root)
        for directory in ("server", "models"):
            shutil.copytree(ROOT / directory, root / directory)
        main = root / "server/main.go"
        source = main.read_text(encoding="utf-8")
        assert '"https://api.itch.io/profile"' in source
        source = source.replace('"https://api.itch.io/profile"', 'fixtureURL()')
        main.write_text(source.replace('"net/http"', '"net/http";"net/http/httptest"') + FIXTURE,
                        encoding="utf-8")
        name = "bas7-itch-" + secrets.token_hex(4)
        cmd = ["docker", "compose", "-p", name, "-f", "docker-compose.yml"]
        env = dict(os.environ, BAS7_NAKAMA_PORT="17350", BAS7_NAKAMA_CONSOLE_PORT="17352")
        api.BASE = "http://127.0.0.1:17350/v2/"
        try:
            subprocess.run(cmd + ["up", "-d", "--wait", "nakama"], cwd=root, env=env, check=True)
            verify()
            verify_kill_wallet()
            if os.getenv("BAS7_TEST_ITCH_EXPORT") == "1":
                verify_local_export()
        finally:
            subprocess.run(cmd + ["down", "--volumes"], cwd=root, env=env, check=True)


if __name__ == "__main__":
    run()
