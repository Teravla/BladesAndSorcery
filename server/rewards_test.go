package main

import "testing"

func TestRewardV3(t *testing.T) {
	state := rewardState{
		Phase: "ended", EndReason: "team_wipe", Room: 3,
		Players: []rewardPlayer{{UserID: "a"}, {UserID: "b", Dead: true, DeathRoom: 2}, {UserID: "c"}, {UserID: "d"}},
		RunLoot: []rewardLoot{{Type: "Treasure", Room: 1, Value: 10}, {Type: "Treasure", Room: 2, Value: 30},
			{Type: "Treasure", Room: 3, Value: 1}, {Type: "Resource", Room: 1, Value: 1000}},
	}
	for id, expected := range map[string]int64{"a": 10, "b": 7} {
		if got, err := calculateReward(state, id); err != nil || got != expected {
			t.Errorf("%s: got %d, %v", id, got, err)
		}
	}
	if _, err := calculateReward(state, "missing"); err == nil {
		t.Error("accepted a non-participant")
	}
	rounding := rewardState{
		Phase: "ended", EndReason: "extracted", Room: 1,
		Players: []rewardPlayer{{UserID: "a", Dead: true, DeathRoom: 1}, {UserID: "b"}},
		RunLoot: []rewardLoot{{Type: "Treasure", Room: 1, Value: 3}},
	}
	for _, id := range []string{"a", "b"} {
		if got, err := calculateReward(rounding, id); err != nil || got != 1 {
			t.Errorf("rounding for %s: got %d, %v", id, got, err)
		}
	}
	rounding.Players[1].UserID = "a"
	if _, err := calculateReward(rounding, "a"); err == nil {
		t.Error("accepted duplicate participants")
	}
	state.RunLoot[0].Value = -1
	if _, err := calculateReward(state, "a"); err == nil {
		t.Error("accepted a negative treasure")
	}
	state.RunLoot[0].Value = maxTreasure
	if _, err := calculateReward(state, "a"); err == nil {
		t.Error("accepted overflowing treasures")
	}
}
