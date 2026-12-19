extends RefCounted


static func hit_chance(accuracy: int, dodge: int) -> int:
	return clampi(accuracy - dodge, 0, 100)


static func stun_chance(stun: int, base_resistance: int, temporary_resistance: int) -> int:
	return clampi(stun - base_resistance - temporary_resistance, 0, 100)


static func succeeds(roll: int, chance: int) -> bool:
	if roll < 0 or roll > 99:
		push_error("Le jet de pourcentage doit être compris entre 0 et 99.")
		return false
	return roll < clampi(chance, 0, 100)


static func damage(base_damage: int, critical: bool, critical_multiplier: float,
		type_multiplier: float, bonus_multiplier: float, soak: int, penetration: int) -> Dictionary:
	if base_damage < 0 or soak < 0 or penetration < 0:
		push_error("Dégâts, armure et pénétration doivent être positifs ou nuls.")
		return {}
	var critical_percent := _percent_multiplier(critical_multiplier)
	var type_percent := _percent_multiplier(type_multiplier)
	var bonus_percent := _percent_multiplier(bonus_multiplier)
	if critical_percent < 0 or type_percent < 0 or bonus_percent < 0:
		return {}
	var after_critical := base_damage
	if critical:
		@warning_ignore("integer_division")
		after_critical = (base_damage * critical_percent + 99) / 100
	@warning_ignore("integer_division")
	var before_soak: int = (after_critical * type_percent * bonus_percent + 5000) / 10000
	var effective_soak := maxi(0, soak - penetration)
	return {
		"after_critical": after_critical,
		"before_soak": before_soak,
		"effective_soak": effective_soak,
		"damage": maxi(0, before_soak - effective_soak),
	}


static func _percent_multiplier(value: float) -> int:
	if not is_finite(value) or value <= 0.0:
		push_error("Le multiplicateur de dégâts doit être positif et fini.")
		return -1
	var percent := roundi(value * 100.0)
	if not is_equal_approx(value * 100.0, float(percent)):
		push_error("Le multiplicateur de dégâts doit être positif et précis au centième.")
		return -1
	return percent


static func potion_healing(max_hp: int, current_hp: int, multiplier: float) -> int:
	if max_hp <= 0 or current_hp < 0 or current_hp > max_hp:
		push_error("Points de vie invalides pour la potion.")
		return -1
	var percent := _percent_multiplier(multiplier)
	if percent < 0:
		return -1
	@warning_ignore("integer_division")
	var amount: int = (max_hp * percent + 50) / 100
	return mini(amount, max_hp - current_hp)
