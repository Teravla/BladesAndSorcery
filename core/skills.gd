extends RefCounted

const TREES := {
	"Warrior": [
		{"id": "vigor", "name": "Endurance", "stat": "max_hp", "amount": 6},
		{"id": "guard", "name": "Garde", "stat": "soak", "amount": 1},
		{"id": "stagger", "name": "Impact", "stat": "stun", "amount": 0.02},
		{"id": "focus", "name": "Précision martiale", "stat": "accuracy", "amount": 0.02},
		{"id": "active", "name": "Frappe écrasante", "description": "135–165 % des dégâts ; étourdit si la cible survit aux dégâts."},
	],
	"Rogue": [
		{"id": "agility", "name": "Vivacité", "stat": "agility", "amount": 0.02},
		{"id": "dodge", "name": "Dérobade", "stat": "dodge", "amount": 0.02},
		{"id": "critical", "name": "Point faible", "stat": "crit_chance", "amount": 0.02},
		{"id": "speed", "name": "Pas légers", "stat": "speed", "amount": 0.02},
		{"id": "active", "name": "Frappe perfide", "description": "110–130 % des dégâts ; critique garanti si l’attaque touche."},
	],
	"Sorcerer": [
		{"id": "magic", "name": "Puissance arcanique", "stat": "damage", "amount": 2},
		{"id": "renewal", "name": "Source magique", "stat": "regen_value", "amount": 1},
		{"id": "precision", "name": "Canalisation", "stat": "accuracy", "amount": 0.02},
		{"id": "critical", "name": "Concentration", "stat": "crit_chance", "amount": 0.02},
		{"id": "active", "name": "Décharge arcanique", "description": "150–190 % des dégâts magiques."},
	],
	"Alchemist": [
		{"id": "vigor", "name": "Constitution", "stat": "max_hp", "amount": 4},
		{"id": "renewal", "name": "Remèdes", "stat": "regen_value", "amount": 1},
		{"id": "dodge", "name": "Réflexes", "stat": "dodge", "amount": 0.02},
		{"id": "drain", "name": "Essence vitale", "stat": "life_drain", "amount": 0.02},
		{"id": "active", "name": "Élixir vital", "description": "Restaure 25–45 % des PV maximum."},
	],
	"Archer": [
		{"id": "precision", "name": "Visée", "stat": "accuracy", "amount": 0.02},
		{"id": "agility", "name": "Mobilité", "stat": "agility", "amount": 0.02},
		{"id": "damage", "name": "Tir puissant", "stat": "damage", "amount": 2},
		{"id": "critical", "name": "Œil perçant", "stat": "crit_chance", "amount": 0.02},
		{"id": "active", "name": "Tir assuré", "description": "130–160 % des dégâts ; tir très précis."},
	],
	"Necromancer": [
		{"id": "vigor", "name": "Vitalité occulte", "stat": "max_hp", "amount": 4},
		{"id": "drain", "name": "Vol d’âme", "stat": "life_drain", "amount": 0.02},
		{"id": "damage", "name": "Magie obscure", "stat": "damage", "amount": 2},
		{"id": "renewal", "name": "Régénération obscure", "stat": "regen_value", "amount": 1},
		{"id": "active", "name": "Moisson d’âme", "description": "130–160 % des dégâts ; +15–45 % de vol de vie."},
	],
}


static func points(record: int) -> int:
	var total := 0
	var threshold := 5
	while threshold <= record:
		total += 1
		threshold += 5 * (1 + floori(total / 10.0))
	return total


static func node(kind: String, id: String) -> Dictionary:
	for entry in TREES.get(kind, []):
		if entry.id == id:
			return entry
	return {}


static func valid_tree(kind: String, tree: Variant, record: int) -> bool:
	if kind not in TREES or not tree is Dictionary or record < 0 or record > 200:
		return false
	var spent := 0
	for id in tree:
		if not id is String:
			return false
		var definition := node(kind, id)
		var rank: Variant = tree[id]
		if definition.is_empty() or not (rank is int or rank is float) or not is_finite(rank) \
				or rank != floor(rank) or rank < 0 or rank > (3 if id == "active" else 5):
			return false
		spent += int(rank)
	var nodes: Array = TREES[kind]
	if int(tree.get(nodes[2].id, 0)) > 0 and int(tree.get(nodes[0].id, 0)) < 2:
		return false
	if int(tree.get(nodes[3].id, 0)) > 0 and int(tree.get(nodes[1].id, 0)) < 2:
		return false
	if int(tree.get("active", 0)) > 0 \
			and (int(tree.get(nodes[2].id, 0)) < 1 or int(tree.get(nodes[3].id, 0)) < 1):
		return false
	return spent <= points(record)


static func can_learn(kind: String, tree: Dictionary, record: int, id: String) -> bool:
	if not valid_tree(kind, tree, record) or node(kind, id).is_empty():
		return false
	var next := tree.duplicate()
	next[id] = int(next.get(id, 0)) + 1
	return valid_tree(kind, next, record)


static func valid_profile(profile: Dictionary) -> bool:
	var records: Variant = profile.get("skill_records", {})
	var trees: Variant = profile.get("skill_trees", {})
	if not records is Dictionary or not trees is Dictionary:
		return false
	for kind in records:
		var record: Variant = records[kind]
		if kind not in TREES or not (record is int or record is float) or not is_finite(record) \
				or record != floor(record) or record < 0 or record > 200:
			return false
	for kind in trees:
		if kind not in TREES or not valid_tree(kind, trees[kind], int(records.get(kind, 0))):
			return false
	return true


static func apply(actor: Dictionary, tree: Dictionary) -> void:
	for entry in TREES[actor.kind]:
		if entry.id == "active":
			continue
		var amount: float = float(entry.amount) * int(tree.get(entry.id, 0))
		if entry.stat == "damage":
			actor.damage_min += int(amount)
			actor.damage_max += int(amount)
		elif entry.stat in ["max_hp", "soak", "regen_value"]:
			actor[entry.stat] += int(amount)
		else:
			actor[entry.stat] = snappedf(actor[entry.stat] + amount, 0.0001)


static func active_power(actor: Dictionary, rank: int) -> float:
	match actor.kind:
		"Warrior":
			actor.stun = 1.0
			return 1.2 + 0.15 * rank
		"Rogue":
			actor.crit_chance = 1.0
			return 1.0 + 0.1 * rank
		"Sorcerer":
			return 1.3 + 0.2 * rank
		"Archer":
			actor.accuracy = 2.0
			return 1.15 + 0.15 * rank
		"Necromancer":
			actor.life_drain += 0.15 * rank
			return 1.15 + 0.15 * rank
	return 1.0
