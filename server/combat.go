package main

import (
	"errors"
	"math"
)

var errInvalidCombat = errors.New("invalid combat values")

func hitChance(accuracy, dodge int64) int64 {
	if accuracy <= dodge {
		return 0
	}
	if dodge < 0 && accuracy > math.MaxInt64+dodge {
		return 100
	}
	return min(100, accuracy-dodge)
}

func stunChance(stun, resistance, temporary int64) (int64, error) {
	if stun < 0 || resistance < 0 || temporary < 0 {
		return 0, errInvalidCombat
	}
	if stun <= resistance || stun-resistance <= temporary {
		return 0, nil
	}
	return min(100, stun-resistance-temporary), nil
}

func rollSucceeds(roll, chance int64) (bool, error) {
	if roll < 0 || roll > 99 {
		return false, errInvalidCombat
	}
	return roll < max(int64(0), min(int64(100), chance)), nil
}

type damageResult struct {
	afterCritical int64
	beforeSoak    int64
	effectiveSoak int64
	damage        int64
}

// Multipliers are expressed in whole percent, as in the V3 combat rules.
func calculateDamage(base int64, critical bool, criticalPercent, typePercent, bonusPercent, soak, penetration int64) (damageResult, error) {
	if base < 0 || soak < 0 || penetration < 0 || criticalPercent <= 0 || typePercent <= 0 || bonusPercent <= 0 {
		return damageResult{}, errInvalidCombat
	}
	afterCritical := base
	if critical {
		if base > (math.MaxInt64-99)/criticalPercent {
			return damageResult{}, errInvalidCombat
		}
		afterCritical = (base*criticalPercent + 99) / 100
	}
	if afterCritical > (math.MaxInt64-5000)/typePercent {
		return damageResult{}, errInvalidCombat
	}
	scaled := afterCritical * typePercent
	if scaled > (math.MaxInt64-5000)/bonusPercent {
		return damageResult{}, errInvalidCombat
	}
	beforeSoak := (scaled*bonusPercent + 5000) / 10000
	effectiveSoak := max(int64(0), soak-penetration)
	return damageResult{afterCritical, beforeSoak, effectiveSoak, max(int64(0), beforeSoak-effectiveSoak)}, nil
}

func potionHealing(maxHP, currentHP, percent int64) (int64, error) {
	if maxHP <= 0 || currentHP < 0 || currentHP > maxHP || percent <= 0 || maxHP > (math.MaxInt64-50)/percent {
		return 0, errInvalidCombat
	}
	return min((maxHP*percent+50)/100, maxHP-currentHP), nil
}
