package main

import (
	"math"
	"testing"
)

func TestCombatV3(t *testing.T) {
	if hitChance(100, 25) != 75 || hitChance(115, 15) != 100 || hitChance(0, 100) != 0 {
		t.Fatal("incorrect hit chance")
	}
	if got, err := stunChance(60, 0, 50); err != nil || got != 10 {
		t.Fatalf("incorrect stun chance: %d %v", got, err)
	}
	for _, tc := range []struct {
		roll, chance int64
		want         bool
	}{{74, 75, true}, {75, 75, false}, {0, -1, false}, {99, 101, true}} {
		if got, err := rollSucceeds(tc.roll, tc.chance); err != nil || got != tc.want {
			t.Errorf("roll %d / %d: got %v, %v", tc.roll, tc.chance, got, err)
		}
	}
	if _, err := rollSucceeds(100, 50); err == nil {
		t.Fatal("accepted out-of-range roll")
	}
	tests := []struct {
		base, critical, kind, bonus, soak, penetration int64
		isCritical                                     bool
		before, damage                                 int64
	}{
		{12, 170, 100, 100, 5, 0, true, 21, 16},
		{15, 170, 70, 100, 3, 0, false, 11, 8},
		{12, 170, 130, 100, 3, 0, true, 27, 24},
		{20, 170, 130, 100, 6, 1, false, 26, 21},
		{14, 170, 100, 100, 4, 0, false, 14, 10},
		{15, 170, 130, 100, 1, 0, false, 20, 19},
		{13, 170, 100, 110, 0, 0, false, 14, 14},
		{8, 170, 100, 100, 10, 0, false, 8, 0},
	}
	for _, tc := range tests {
		got, err := calculateDamage(tc.base, tc.isCritical, tc.critical, tc.kind, tc.bonus, tc.soak, tc.penetration)
		if err != nil || got.beforeSoak != tc.before || got.damage != tc.damage {
			t.Errorf("damage %+v: got %+v, %v", tc, got, err)
		}
	}
	if got, err := potionHealing(85, 10, 25); err != nil || got != 21 {
		t.Fatalf("incorrect healing: %d %v", got, err)
	}
	if got, err := potionHealing(85, 80, 25); err != nil || got != 5 {
		t.Fatalf("incorrect capped healing: %d %v", got, err)
	}
	if _, err := calculateDamage(math.MaxInt64, true, 170, 100, 100, 0, 0); err == nil {
		t.Fatal("accepted overflowing damage")
	}
	if _, err := potionHealing(85, 86, 25); err == nil {
		t.Fatal("accepted invalid health")
	}
}
