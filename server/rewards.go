package main

import "errors"

const maxTreasure int64 = 1317624576693539401

var errInvalidReward = errors.New("invalid expedition reward state")

type rewardPlayer struct {
	UserID    string `json:"userId"`
	Dead      bool   `json:"dead"`
	DeathRoom int64  `json:"deathRoom"`
}

type rewardLoot struct {
	ID    string `json:"id"`
	Type  string `json:"type"`
	Room  int64  `json:"room"`
	Value int64  `json:"value"`
}

type rewardState struct {
	Phase     string         `json:"phase"`
	EndReason string         `json:"endReason"`
	Room      int64          `json:"room"`
	Players   []rewardPlayer `json:"players"`
	RunLoot   []rewardLoot   `json:"runLoot"`
}

func calculateReward(state rewardState, userID string) (int64, error) {
	if state.Phase != "ended" || (state.EndReason != "victory" && state.EndReason != "extracted" && state.EndReason != "team_wipe") ||
		state.Room < 0 || state.Room > maxTreasure || len(state.Players) == 0 || len(state.Players) > 4 || state.RunLoot == nil {
		return 0, errInvalidReward
	}

	ids := make(map[string]bool, len(state.Players))
	var player rewardPlayer
	found := false
	for _, member := range state.Players {
		if member.UserID == "" || ids[member.UserID] {
			return 0, errInvalidReward
		}
		ids[member.UserID] = true
		if member.UserID == userID {
			player = member
			found = true
		}
	}
	if !found {
		return 0, errInvalidReward
	}
	lastRoom := state.Room
	if player.Dead {
		if player.DeathRoom < 1 || player.DeathRoom > lastRoom {
			return 0, errInvalidReward
		}
		lastRoom = player.DeathRoom
	}
	var total int64
	for _, item := range state.RunLoot {
		if item.Type == "" {
			return 0, errInvalidReward
		}
		if item.Type != "Treasure" {
			continue
		}
		if item.Room < 1 || item.Room > state.Room || item.Value < 0 || item.Value > maxTreasure-total {
			return 0, errInvalidReward
		}
		if item.Room <= lastRoom {
			total += item.Value
		}
	}
	denominator := int64(len(state.Players))
	if player.Dead {
		total *= 7
		denominator *= 10
	}
	return total / denominator, nil
}

func (r *expedition) materialsFor(player *fighter) (map[string]int, error) {
	materials := map[string]int{}
	if player == nil || r.player(player.User) == nil || len(r.Players) == 0 {
		return nil, errInvalidReward
	}
	next := 0
	assigned := map[string]map[string]int{}
	for _, drop := range r.RunLoot {
		if drop.Type != "Resource" {
			continue
		}
		if drop.ID == "" || drop.Room < 1 || drop.Room > int64(r.Room) {
			return nil, errInvalidReward
		}
		if !r.SharedMaterials {
			if !player.Dead || drop.Room <= player.DeathRoom {
				materials[drop.ID]++
			}
			continue
		}
		if assigned[drop.ID] == nil {
			assigned[drop.ID] = map[string]int{}
		}
		chosen := -1
		for offset := 0; offset < len(r.Players); offset++ {
			index := (next + offset) % len(r.Players)
			member := r.Players[index]
			if member.Dead && drop.Room > member.DeathRoom {
				continue
			}
			if chosen < 0 || assigned[drop.ID][member.User] < assigned[drop.ID][r.Players[chosen].User] {
				chosen = index
			}
		}
		if chosen < 0 {
			return nil, errInvalidReward
		}
		member := r.Players[chosen]
		assigned[drop.ID][member.User]++
		if member.User == player.User {
			materials[drop.ID]++
		}
		next = (chosen + 1) % len(r.Players)
	}
	return materials, nil
}
