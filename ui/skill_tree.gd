extends Control

signal closed
signal learn_requested(kind: String, id: String)

const Skills = preload("res://core/skills.gd")
const Items = preload("res://core/items.gd")
const Kit = preload("res://ui/kit.gd")

var u: Kit
var profile := {}
var selected := "Warrior"
var notice := ""
var store


func setup(kit: Kit, progress: Dictionary, initial_kind := "Warrior") -> void:
	u = kit
	selected = initial_kind if initial_kind in Skills.TREES else "Warrior"
	update_profile(progress)


func update_profile(progress: Dictionary) -> void:
	profile = progress.duplicate(true)
	_render()


func watch_store(account_store) -> void:
	store = account_store
	store.sync_changed.connect(_sync_status)


func _sync_status() -> void:
	if store.session == null:
		notice = "Session déconnectée ; progression non enregistrée."
		_render()
		return
	if store.sync_failed:
		notice = "Échec de synchronisation."
	elif store.syncing:
		notice = "Enregistrement en cours."
	else:
		notice = "Progression enregistrée."
	update_profile(store.session.profile)


func _render() -> void:
	u.clear(self)
	var shade := ColorRect.new()
	shade.color = Color("05080de8")
	shade.mouse_filter = MOUSE_FILTER_STOP
	u.place(self, shade, Rect2(0, 0, 1440, 900))
	var panel := u.panel(self, Rect2(220, 55, 1000, 790))
	u.label(panel, "Arbre de compétences", Rect2(26, 12, 690, 54), 32, u.GOLD, HORIZONTAL_ALIGNMENT_LEFT, true)
	u.button(panel, "Retour", Rect2(824, 16, 150, 48), closed.emit)
	var classes := OptionButton.new()
	for kind in Skills.TREES:
		classes.add_item(u.CLASS_NAMES[kind])
		classes.set_item_metadata(classes.item_count - 1, kind)
		if kind == selected:
			classes.select(classes.item_count - 1)
	classes.item_selected.connect(func(index): selected = classes.get_item_metadata(index); _render())
	u.place(panel, classes, Rect2(28, 79, 300, 48))
	var record: int = int(profile.get("skill_records", {}).get(selected, 0))
	var tree: Dictionary = profile.get("skill_trees", {}).get(selected, {})
	var spent := 0
	for rank in tree.values():
		spent += int(rank)
	u.label(panel, "Record : salle %d · Points disponibles : %d" % [record, Skills.points(record) - spent],
		Rect2(350, 79, 620, 48), 19, u.SEA)
	var nodes: Array = Skills.TREES[selected]
	for i in nodes.size():
		var entry: Dictionary = nodes[i]
		var row := u.panel(panel, Rect2(28, 143 + i * 105, 944, 94), "inset")
		var rank := int(tree.get(entry.id, 0))
		var maximum := 3 if entry.id == "active" else 5
		u.label(row, "%s  ·  %d / %d" % [entry.name, rank, maximum], Rect2(15, 5, 600, 33), 20, u.GOLD)
		var description: String = entry.get("description", "")
		if entry.id != "active":
			var stat: String = entry.stat
			var amount: float = entry.amount
			var text := "+%d" % int(amount) if stat in ["max_hp", "soak", "regen_value", "damage"] \
				else Items.percent_text(amount) + " %"
			description = "%s %s par rang" % [text, "dégâts min. et max." if stat == "damage" else Items.LABELS[stat]]
		if i == 2 or i == 3:
			description += " · nécessite 2 rangs de " + nodes[i - 2].name
		elif i == 4:
			description += " · nécessite les deux talents précédents"
		u.label(row, description, Rect2(15, 41, 720, 42), 16, u.MUTED)
		var button := u.button(row, "Apprendre", Rect2(752, 19, 173, 54),
			learn_requested.emit.bind(selected, entry.id), "primary")
		button.disabled = not Skills.can_learn(selected, tree, record, entry.id)
	u.label(panel, "1 point tous les 5 records de salle (10 fois), puis tous les 10, 15, etc.",
		Rect2(30, 685, 930, 30), 16, u.MUTED)
	u.label(panel, "Les talents s’appliquent aux nouvelles aventures. " + notice,
		Rect2(30, 720, 730, 36), 17, u.SEA if notice.is_empty() else u.GOLD)
	if store != null and store.sync_failed:
		u.button(panel, "Réessayer", Rect2(780, 715, 190, 45), store.flush)
