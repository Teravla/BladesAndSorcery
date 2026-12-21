"""Run against the isolated development Compose stack only."""

import base64
import concurrent.futures
import json
import os
import secrets
import subprocess
import time
from urllib import request, error

VERSION = "bas7-v3.6"
BASE = "http://127.0.0.1:%d/v2/" % int(os.getenv("BAS7_NAKAMA_PORT", "7350"))
BASIC = "Basic " + base64.b64encode(b"defaultkey:").decode()


def call(path, body, auth=BASIC, method="POST", reject=False):
    req = request.Request(
        BASE + path,
        json.dumps(body).encode(),
        method=method,
        headers={"Authorization": auth, "Content-Type": "application/json"},
    )
    try:
        with request.urlopen(req, timeout=10) as result:
            assert not reject, f"Unexpected success on {path}"
            return json.load(result)
    except error.HTTPError as exc:
        if reject and (
            exc.code == reject or (reject is True and exc.code in (400, 401, 403, 412))
        ):
            return
        raise AssertionError((path, exc.code, exc.read()[:180])) from exc


def login(mail):
    result = call(
        "account/authenticate/email?create=true",
        {"email": mail, "password": "test-password", "vars": {"bas7": VERSION}},
    )
    token = result["token"]
    uid = json.loads(base64.urlsafe_b64decode(token.split(".")[1] + "==="))["uid"]
    return uid, "Bearer " + token


def rpc(auth, kind, **fields):
    result = call(
        "rpc/bas7?unwrap=true", dict(version=VERSION, type=kind, **fields), auth
    )
    assert "error" not in result, (kind, result.get("error"))
    return result


def repeat(fn):
    with concurrent.futures.ThreadPoolExecutor(4) as pool:
        return list(pool.map(lambda _: fn(), range(4)))


def check_solo():
    assert os.getenv("BAS7_NAKAMA_LOCAL") == "1"
    uid, token = login(secrets.token_hex(8) + "@example.invalid")
    try:
        prepared = rpc(token, "join", dungeon="dungeon_01")["state"]
        solo = rpc(
            token, "start_solo", runId=prepared["runId"], revision=prepared["revision"]
        )["state"]
        assert solo["phase"] == "combat" and len(solo["players"]) == 1
        assert solo["leader"] == uid and solo["map"]
        rpc(token, "escape", runId=solo["runId"], revision=solo["revision"])
    finally:
        call("account", {}, token, "DELETE")
    print("OK - solo start as leader")


def run():
    assert os.getenv("BAS7_NAKAMA_LOCAL") == "1"
    check_solo()
    mails = [secrets.token_hex(8) + "@example.invalid" for _ in range(4)]
    call(
        "account/authenticate/email?create=true",
        dict(email=mails[0], password="test-password"),
        reject=True,
    )
    users = dict(login(mail) for mail in mails)
    assert len(users) == 4
    auth = next(iter(users.values()))
    obj = {"collection": "bas7_profiles", "key": "profile", "value": '{"wallet":9999}'}
    call("storage", {"objects": [obj]}, auth, "PUT", reject=True)
    call(
        "storage/delete",
        {"object_ids": [{"collection": "bas7_profiles", "key": "profile"}]},
        auth,
        "PUT",
        reject=True,
    )
    path = "rpc/bas7?unwrap=true"
    for payload in [
        dict(type="profile", version="old"),
        dict(type="join", version=VERSION, wallet=9999),
        dict(type="attack", version=VERSION, actor="another"),
    ]:
        call(path, payload, auth, reject=True)
    for payload in [
        dict(type="join", dungeon="hell"),
        dict(type="equip", item="MilitiaSword"),
        dict(
            type="buy",
            vendor="Merchant",
            item="Cloth",
            transaction=secrets.token_hex(16),
        ),
    ]:
        assert call(path, dict(version=VERSION, **payload), auth).get("error")
    with concurrent.futures.ThreadPoolExecutor(4) as pool:
        replies = list(
            pool.map(lambda a: rpc(a, "join", dungeon="dungeon_01"), users.values())
        )
    ids = {x["state"]["runId"] for x in replies}
    assert len(ids) == 1
    rid = ids.pop()
    state = rpc(auth, "poll", runId=rid)["state"]
    assert len(state["players"]) == 4

    def command(who, kind, **kw):
        nonlocal state
        state = rpc(users[who], kind, runId=rid, revision=state["revision"], **kw)[
            "state"
        ]

    def denied(who, kind, **kw):
        payload = dict(
            version=VERSION, type=kind, runId=rid, revision=state["revision"], **kw
        )
        result = call(path, payload, users[who])
        assert result.get("error") and result["state"]["revision"] == state["revision"]
        return result["error"]

    leader = next(iter(users))
    assert "groupe" in denied(leader, "start_solo")
    denied(leader, "select", hero="MAGE")
    command(leader, "leader", target=leader)
    for uid in users:
        command(uid, "ready")
    assert state["phase"] == "combat" and state["leader"] == leader
    turn = state["currentTurn"][2:]
    enemy = state["enemies"][0]["id"]
    denied(next(u for u in users if u != turn), "attack", target=enemy)
    denied(turn, "attack", target="unknown")
    old = state["revision"]
    outcomes = repeat(
        lambda: call(
            path,
            dict(type="attack", version=VERSION, runId=rid, revision=old, target=enemy),
            users[turn],
        )
    )
    assert sum("error" not in reply for reply in outcomes) == 1
    state = outcomes[0]["state"]
    if os.getenv("BAS7_RESTART_TEST") == "1":
        subprocess.run(
            ["docker", "compose", "kill", "-s", "SIGKILL", "nakama"], check=True
        )
        subprocess.run(
            ["docker", "compose", "up", "-d", "--wait", "nakama"], check=True
        )
        time.sleep(1)
    users = dict(login(mail) for mail in mails)
    assert rpc(users[leader], "profile")["activeRun"] == rid
    restored = rpc(users[leader], "join", dungeon="dungeon_01")["state"]
    assert restored == state, "state changed after reconnect"
    for _ in range(2000):
        if state["phase"] == "reward":
            rooms = state["map"]
            boss = state["bossRoom"]
            if rooms[boss]["cleared"]:
                break
            current = state["currentRoom"]
            previous = {current: None}
            queue = [current]
            goal = None
            while queue:
                candidate = queue.pop(0)
                if candidate != boss and not rooms[candidate]["cleared"]:
                    goal = candidate
                    break
                for neighbor in rooms[candidate]["neighbors"]:
                    if neighbor != boss and neighbor not in previous:
                        previous[neighbor] = candidate
                        queue.append(neighbor)
            if goal is None:
                previous = {current: None}
                queue = [current]
                while queue:
                    candidate = queue.pop(0)
                    if candidate == boss:
                        goal = candidate
                        break
                    for neighbor in rooms[candidate]["neighbors"]:
                        if neighbor not in previous:
                            previous[neighbor] = candidate
                            queue.append(neighbor)
            assert goal is not None
            while previous[goal] != current:
                goal = previous[goal]
            command(state["leader"], "next_room", target=str(goal))
        else:
            assert state["phase"] == "combat", (state["phase"], state.get("endReason"))
            target = next(e["id"] for e in state["enemies"] if e["hp"] > 0)
            command(state["currentTurn"][2:], "attack", target=target)
    assert state["room"] == 8 and any(e["boss"] for e in state["enemies"])
    last = state["revision"]
    ends = repeat(
        lambda: rpc(
            users[state["leader"]],
            "next_room",
            runId=rid,
            revision=last,
            target="finish",
        )
    )
    assert all(x["state"]["endReason"] == "victory" for x in ends)
    for uid, token in users.items():
        profile = rpc(token, "profile")["profile"]
        assert profile["games"] == 1 and sum(profile["resources"].values()) > 0
        assert profile["wallet"] == ends[0]["state"]["rewards"][uid]
        wallet = json.loads(call("account", {}, token, "GET")["wallet"])
        assert wallet.get("gold", 0) == profile["wallet"]
        assert {k[6:]: v for k, v in wallet.items() if k.startswith("kills:")} == profile["kills"]
        if profile["wins"]:
            assert profile["heroes"]["WARRIOR"] and profile["completed"]["D01"]
    token = users[state["leader"]]
    amount = rpc(token, "profile")["profile"]["wallet"]
    purchase = dict(
        item="IronIngot", vendor="Blacksmith", transaction=secrets.token_hex(16)
    )
    for reply in repeat(lambda: rpc(token, "buy", **purchase)):
        assert reply["profile"]["wallet"] == amount - 12
    rpc(
        token,
        "buy",
        item="IronIngot",
        vendor="Blacksmith",
        transaction=secrets.token_hex(16),
    )
    data = rpc(
        token,
        "buy",
        item="MilitiaSword",
        vendor="Blacksmith",
        transaction=secrets.token_hex(16),
    )["profile"]
    assert (
        data["merchant_inventory"]["IronIngot"] == 0
        and data["equipmentLevels"]["weapon"] == 1
    )
    assert (
        json.loads(call("account", {}, token, "GET")["wallet"])["gold"]
        == data["wallet"]
        == amount - 44
    )
    rpc(token, "equip", item="MilitiaSword")
    prepared = rpc(token, "join", dungeon="dungeon_01")["state"]
    assert prepared["players"][0]["equipment"]["Weapon"] == "MilitiaSword"
    rpc(token, "leave", runId=prepared["runId"], revision=prepared["revision"])
    # Use another party member to check the black market independently.
    buyer = next(
        t
        for t in users.values()
        if t != token and rpc(t, "profile")["profile"]["wallet"] >= 50
    )
    before = rpc(buyer, "profile")["profile"]["wallet"]
    for item in ("ApprenticeRobe", "AshBomb"):
        purchase = dict(
            item=item, vendor="BlackMarket", transaction=secrets.token_hex(16)
        )
        for reply in repeat(lambda: rpc(buyer, "buy", **purchase)):
            assert reply["profile"]["merchant_inventory"][item] == 1
        rpc(buyer, "equip", item=item)
    profile = rpc(buyer, "profile")["profile"]
    assert profile["wallet"] == before - 50 and profile["distinctArtifacts"] == 1
    prepared = rpc(buyer, "join", dungeon="dungeon_01")["state"]
    assert prepared["players"][0]["equipment"] == {
        "Apparel": "ApprenticeRobe",
        "Artifact1": "AshBomb",
    }
    rpc(buyer, "leave", runId=prepared["runId"], revision=prepared["revision"])
    for item in ("ApprenticeRobe", "AshBomb"):
        rpc(buyer, "unequip", item=item)
    assert not rpc(buyer, "profile")["profile"]["equipmentByHero"]["ADVENTURER"]
    assert call(path, dict(version=VERSION, type="shop_hero", hero="MAGE"), buyer).get(
        "error"
    )
    assert call(
        path, dict(version=VERSION, type="equip", hero="MAGE", item="AshBomb"), buyer
    ).get("error")
    rpc(buyer, "equip", item="AshBomb")
    sale = dict(item="AshBomb", vendor="Merchant", transaction=secrets.token_hex(16))
    for reply in repeat(lambda: rpc(buyer, "sell", **sale)):
        assert reply["profile"]["wallet"] == before - 35
        assert "AshBomb" not in reply["profile"]["merchant_inventory"]
        assert not reply["profile"]["equipmentByHero"]["ADVENTURER"]
    winner = next(t for t in users.values() if rpc(t, "profile")["profile"]["wins"])
    profile = rpc(winner, "profile")["profile"]
    if not profile["merchant_inventory"].get("PeasantTunic"):
        rpc(
            winner,
            "buy",
            item="PeasantTunic",
            vendor="BlackMarket",
            transaction=secrets.token_hex(16),
        )
    for hero in ("ADVENTURER", "WARRIOR"):
        rpc(winner, "equip", item="PeasantTunic", hero=hero)
    rpc(winner, "unequip", item="PeasantTunic", hero="ADVENTURER")
    rpc(winner, "shop_hero", hero="WARRIOR")
    profile = rpc(winner, "profile")["profile"]
    assert (
        profile["selectedHero"] == "WARRIOR"
        and profile["merchant_inventory"]["PeasantTunic"] == 1
    )
    assert "Apparel" not in profile["equipmentByHero"]["ADVENTURER"]
    prepared = rpc(winner, "join", dungeon="dungeon_01")["state"]
    assert (
        prepared["players"][0]["hero"] == "WARRIOR"
        and prepared["players"][0]["equipment"]["Apparel"] == "PeasantTunic"
    )
    prepared = rpc(
        winner,
        "select",
        hero="ADVENTURER",
        runId=prepared["runId"],
        revision=prepared["revision"],
    )["state"]
    assert "Apparel" not in prepared["players"][0]["equipment"]
    assert rpc(winner, "profile")["profile"]["selectedHero"] == "ADVENTURER"
    rpc(winner, "leave", runId=prepared["runId"], revision=prepared["revision"])
    print("OK - 4 users, authorization, replay, recovery, victory, rewards and trade")


if __name__ == "__main__":
    run()
