from copy import deepcopy
from decimal import Decimal, ROUND_CEILING, ROUND_HALF_UP
from pathlib import Path
import unittest
import xml.etree.ElementTree as ET

import xmlschema

MODELS = Path(__file__).resolve().parents[1] / "models"
LANGUAGE = MODELS.parent / "language"
SCHEMA_LOCATION = "{http://www.w3.org/2001/XMLSchema-instance}noNamespaceSchemaLocation"


def load_model(relative_path):
    path = MODELS / relative_path
    root = ET.parse(path).getroot()
    schema = xmlschema.XMLSchema11(path.parent / root.attrib[SCHEMA_LOCATION])
    return schema, root


class ModelSchemasTest(unittest.TestCase):
    def test_all_models_validate(self):
        paths = sorted(MODELS.rglob("*.xml"))
        self.assertTrue(paths)
        for path in paths:
            with self.subTest(path=path):
                root = ET.parse(path).getroot()
                schema = xmlschema.XMLSchema11(
                    path.parent / root.attrib[SCHEMA_LOCATION]
                )
                schema.validate(root)

    def test_language_xml_well_formed(self):
        paths = sorted(LANGUAGE.rglob("*.xml"))
        self.assertTrue(paths)
        for path in paths:
            with self.subTest(path=path):
                ET.parse(path)

    def test_adventure_references_use_shared_models(self):
        _, heroes = load_model("entities/heroes.xml")
        profiles = {p.get("id") for p in heroes.findall("EquipmentProfiles/EquipmentProfile")}
        for hero in heroes.findall("Hero[@localOrder]"):
            self.assertIn(hero.get("localEquipmentProfile", hero.get("equipmentProfile")), profiles)
            self.assertTrue((LANGUAGE / "en/classes" / (hero.get("localKind") + ".xml")).is_file())
        _, apparel = load_model("items/apparel.xml")
        self.assertIsNotNone(apparel.find(f"Item[@id='{heroes.get('localApparel')}']"))
        _, artifacts = load_model("items/artifact.xml")
        self.assertEqual(len(artifacts.findall("Item[@localOrder]")), 9)
        labels = ET.parse(LANGUAGE / "fr/items.xml").findall("Item")
        names = {node.get("id") for node in labels if node.get("name", "").strip()}
        self.assertEqual(len(names), len(labels))
        for path in (MODELS / "items").glob("*.xml"):
            for entry in ET.parse(path).getroot():
                if entry.get("type") != "Resource":
                    self.assertIn(entry.get("id"), names)

    def test_enemy_names_by_gender(self):
        schema, root = load_model("enemy_names.xml")
        for gender in ("Female", "Male"):
            for kind, count in (("Prefixes", 5), ("Suffixes", 24)):
                words = root.findall(f"Common/{kind}/{gender}/Word")
                self.assertEqual(len(words), count)
        for path, attribute, value in (
            ("EnemiesByGender/Male/Enemy", "id", "Lich"),
            ("EnemiesByGender/Female/Enemy", "id", "Dragon"),
            ("EnemiesByGender/Female/Enemy", "label", " "),
        ):
            candidate = deepcopy(root)
            candidate.find(path).set(attribute, value)
            self.assertFalse(schema.is_valid(candidate))
        candidate = deepcopy(root)
        suffixes = candidate.find("Common/Suffixes/Female")
        suffixes.append(deepcopy(suffixes[0]))
        self.assertFalse(schema.is_valid(candidate))

    def test_damage_affinities_validate_references_and_multipliers(self):
        schema, root = load_model("damage_types.xml")
        for attribute, value in (
            ("against", "Unknown"),
            ("multiplier", "0"),
            ("multiplier", "10.01"),
            ("multiplier", "1.234"),
        ):
            with self.subTest(attribute=attribute, value=value):
                candidate = deepcopy(root)
                candidate.find("DamageType/Effectiveness").set(attribute, value)
                self.assertFalse(schema.is_valid(candidate))
        candidate = deepcopy(root)
        damage_type = candidate.find("DamageType")
        damage_type.append(deepcopy(damage_type.find("Effectiveness")))
        self.assertFalse(schema.is_valid(candidate))

    def test_dungeon_catalog_rejects_invalid_requirements_and_rooms(self):
        schema, root = load_model("dungeons.xml")
        self.assertEqual(len(root.findall("Dungeon")), 11)
        self.assertEqual(root.find("Dungeon[@id='D01']").get("rooms"), "8")
        self.assertEqual(root.find("Dungeon[@id='H01']").get("rooms"), "infinite")
        self.assertEqual(
            len(root.findall("Dungeon[@id='D03']/UnlockConditions/Any/Condition")), 2
        )
        for path, attribute, value in (
            ("Dungeon[@id='D01']", "rooms", "0"),
            ("Dungeon[@id='H01']", "rooms", "10"),
            (
                "Dungeon[@id='D02']/UnlockConditions/Condition[@type='enemyKills']",
                "target",
                "DRAGON",
            ),
            (
                "Dungeon[@id='D02']/UnlockConditions/Condition[@type='enemyKills']",
                "minimum",
                "0",
            ),
            (
                "Dungeon[@id='D04']/UnlockConditions/Condition[@type='crafted']",
                "target",
                "shield",
            ),
        ):
            with self.subTest(path=path, attribute=attribute):
                candidate = deepcopy(root)
                candidate.find(path).set(attribute, value)
                self.assertFalse(schema.is_valid(candidate))
        candidate = deepcopy(root)
        del candidate.find(
            "Dungeon[@id='D02']/UnlockConditions/Condition[@type='dungeonCompleted']"
        ).attrib["target"]
        self.assertFalse(schema.is_valid(candidate))
        candidate = deepcopy(root)
        del candidate.find("Dungeon[@id='D01']/Boss").attrib["enemy"]
        self.assertFalse(schema.is_valid(candidate))
        candidate = deepcopy(root)
        candidate.find("Dungeon[@id='H01']/Boss").set("enemy", "SLIME")
        self.assertFalse(schema.is_valid(candidate))

    def test_weapon_requires_damage_type(self):
        schema, root = load_model("items/weapon.xml")
        weapon = root.find("Item[@type='Weapon']")
        del weapon.attrib["damageType"]
        self.assertFalse(schema.is_valid(root))

    def test_non_weapon_rejects_damage_type(self):
        schema, root = load_model("items/treasure.xml")
        root.find("Item[@type='Treasure']").set("damageType", "Cut")
        self.assertFalse(schema.is_valid(root))

    def test_unknown_item_type_is_rejected(self):
        schema, root = load_model("items/treasure.xml")
        root.find("Item[@type='Treasure']").set("type", "Unknown")
        self.assertFalse(schema.is_valid(root))

    def test_category_catalogues_have_unique_items_and_valid_materials(self):
        categories = {
            "apparel": "Apparel",
            "armor": "Armor",
            "weapon": "Weapon",
            "artifact": "Artifact",
            "treasure": "Treasure",
            "resource": "Resource",
        }
        ids = set()
        material_refs = set()
        for filename, category in categories.items():
            with self.subTest(category=category):
                schema, root = load_model(f"items/{filename}.xml")
                schema.validate(root)
                self.assertEqual(root.get("category"), category)
                for item in root.findall("Item"):
                    self.assertEqual(item.get("type"), category)
                    self.assertNotIn(item.get("id"), ids)
                    ids.add(item.get("id"))
                material_refs.update(
                    material.get("ref")
                    for material in root.findall("Item/Cost/Material")
                )
        _, resources = load_model("items/resource.xml")
        self.assertTrue(material_refs)
        self.assertLessEqual(
            material_refs, {item.get("id") for item in resources.findall("Item")}
        )
        self.assertEqual(len(ids), 138)

    def test_category_items_validate_costs_and_preserve_missing_values(self):
        schema, weapons = load_model("items/weapon.xml")
        weapon = weapons.find("Item[@id='BalancedDagger']")
        self.assertEqual(weapon.find("Cost").get("amount"), "20")
        self.assertEqual(
            weapon.find("Cost/Material").attrib, {"ref": "IronIngot", "quantity": "1"}
        )

        candidate = deepcopy(weapons)
        candidate.find("Item/Cost").set("amount", "-1")
        self.assertFalse(schema.is_valid(candidate))
        candidate = deepcopy(weapons)
        candidate.find("Item/Cost/Material").set("quantity", "0")
        self.assertFalse(schema.is_valid(candidate))
        candidate = deepcopy(weapons)
        candidate.set("category", "Armor")
        self.assertFalse(schema.is_valid(candidate))

        _, artifacts = load_model("items/artifact.xml")
        lens = artifacts.find("Item[@id='SoulLens']")
        self.assertIsNone(lens.find("Effects/CritChance"))
        self.assertIsNone(lens.find("Effects/LifeDrain"))
        self.assertEqual(
            lens.find("Unresolved").attrib,
            {"field": "CritChance", "status": "incomplete", "direction": "positive"},
        )

    def test_stats_damage_range_assertion(self):
        schema, root = load_model("entities/ennemies.xml")
        root.find("Enemy/Stats/DamageMin").text = "100"
        self.assertFalse(schema.is_valid(root))

    def test_base_stat_bounds(self):
        schema, root = load_model("entities/ennemies.xml")
        for field, value in (
            ("MaxHP", "0"),
            ("DamageMin", "-1"),
            ("DamageMax", "-1"),
            ("Score", "-1"),
        ):
            with self.subTest(field=field):
                candidate = deepcopy(root)
                stats = candidate.find("Enemy/Stats")
                stats.find(field).text = value
                self.assertFalse(schema.is_valid(candidate))

    def test_signed_effects_and_unordered_fields(self):
        schema, root = load_model("traits.xml")
        trait = root.find("Trait[@id='Standard']")
        effects = ET.SubElement(trait, "Effects")
        for field, value in (
            ("DamageMultiplier", "0.1"),
            ("Score", "-1"),
            ("DamageMax", "-1"),
            ("DamageMin", "-1"),
            ("MaxHP", "-1"),
            ("HPMultiplier", "0.1"),
        ):
            ET.SubElement(effects, field).text = value
        ET.SubElement(effects, "RegenValue").text = "2"
        effects.find("DamageMin").text = "3"
        schema.validate(root)

    def test_stats_accept_multipliers_and_enforce_regen_limit(self):
        common = (MODELS / "schema/common.xsd").as_uri()
        schema = xmlschema.XMLSchema11(
            '<xs:schema xmlns:xs="http://www.w3.org/2001/XMLSchema" version="1.1">'
            f'<xs:include schemaLocation="{common}"/>'
            '<xs:element name="Stats" type="StatFields"/>'
            "</xs:schema>"
        )
        stats = ET.fromstring(
            "<Stats><MaxHP>10</MaxHP><RegenValue>1</RegenValue></Stats>"
        )
        ET.SubElement(stats, "HPMultiplier").text = "0.1"
        ET.SubElement(stats, "DamageMultiplier").text = "0.2"
        schema.validate(stats)
        stats.find("RegenValue").text = "100"
        self.assertFalse(schema.is_valid(stats))

    def test_standard_tier_assertion(self):
        schema, root = load_model("tier.xml")
        root.find("Tier[@id='Standard']").set("hp", "2")
        self.assertFalse(schema.is_valid(root))

    def test_duplicate_modifier_assertion(self):
        schema, root = load_model("entities/ennemies.xml")
        modifiers = root.find("Enemy/Modifiers")
        modifiers.append(deepcopy(modifiers[0]))
        self.assertFalse(schema.is_valid(root))

    def test_enemy_ability_parameters_are_typed_and_match_their_owner(self):
        schema, root = load_model("entities/ennemies.xml")
        schema.validate(root)
        for path, attribute, value in (
            ("Enemy[@id='SLIME']/Ability/StickyResidue", "chance", "1.5"),
            ("Enemy[@id='SLIME']/Ability/StickyResidue", "initiativeRolls", "0"),
            ("Enemy[@id='GOBLIN']/Ability/ScrapShield", "bonusSoak", "-1"),
            ("Enemy[@id='LICH']/Ability/DeathMark/ChargedAttack", "min", "20"),
            ("Enemy[@id='WOLF']/Ability", "id", "ambush"),
            ("Enemy[@id='ASSASSIN']/Indicators/Indicator", "condition", "unknown"),
        ):
            with self.subTest(path=path, attribute=attribute):
                candidate = deepcopy(root)
                candidate.find(path).set(attribute, value)
                self.assertFalse(schema.is_valid(candidate))

        candidate = deepcopy(root)
        del candidate.find("Enemy[@id='LICH']/Ability/DeathMark").attrib[
            "targetUnavailable"
        ]
        self.assertFalse(schema.is_valid(candidate))
        candidate = deepcopy(root)
        candidate.find("Enemy[@id='ASSASSIN']/Stats/Speed").text = "0.45"
        self.assertFalse(schema.is_valid(candidate))

    def test_enemy_model_has_no_prose(self):
        _, root = load_model("entities/ennemies.xml")
        for element in root.iter():
            with self.subTest(element=element.tag):
                if element.text and element.text.strip():
                    self.assertRegex(element.text.strip(), r"^-?\d+(\.\d+)?$")
                for name, value in element.attrib.items():
                    if name != SCHEMA_LOCATION:
                        self.assertRegex(value, r"^[A-Za-z0-9_.-]+$")

    def test_unlock_conditions(self):
        common = (MODELS / "schema/common.xsd").as_uri()
        schema = xmlschema.XMLSchema11(
            '<xs:schema xmlns:xs="http://www.w3.org/2001/XMLSchema" version="1.1">'
            f'<xs:include schemaLocation="{common}"/>'
            '<xs:element name="UnlockConditions" type="ConditionGroupType"/>'
            "</xs:schema>"
        )
        for path in ("traits.xml",):
            root = ET.parse(MODELS / path).getroot()
            conditions = list(root.iter("UnlockConditions"))
            self.assertTrue(conditions)
            for condition in conditions:
                with self.subTest(path=path, condition=ET.tostring(condition)):
                    schema.validate(condition)

        for condition in (
            '<Condition statistic="enemyKills" minimum="1"/>',
            '<Condition statistic="completedDungeons" minimum="1" enemy="WOLF"/>',
            '<Condition statistic="enemyKills" minimum="0" enemy="WOLF"/>',
            '<Condition statistic="unknown" minimum="1"/>',
            '<Condition statistic="completedDungeons"/>',
            "<Condition>Complete a dungeon</Condition>",
            "<Any/>",
        ):
            with self.subTest(condition=condition):
                self.assertFalse(
                    schema.is_valid(f"<UnlockConditions>{condition}</UnlockConditions>")
                )

    def test_unknown_equipment_profile(self):
        schema, root = load_model("entities/heroes.xml")
        root.find("Hero").set("equipmentProfile", "MISSING")
        self.assertFalse(schema.is_valid(root))

    def test_hero_chances_and_abilities_are_typed(self):
        schema, root = load_model("entities/heroes.xml")
        schema.validate(root)
        self.assertEqual(root.find("Hero[@id='HUNTER']/Stats/Accuracy").text, "120")
        for path, attribute, value in (
            ("Hero[@id='HUNTER']/Stats/Dodge", None, "1.5"),
            ("Hero[@id='HUNTER']/Stats/Dodge", None, "101"),
            ("Hero[@id='ROGUE']/Stats/Speed", None, "0.8"),
            ("Hero[@id='ROGUE']/Ability/Momentum", "diceCount", "0"),
            ("Hero[@id='MAGE']/Ability", "id", "deadeye"),
            ("Hero[@id='ALCHEMIST']/Ability/HealingPotion", "maxHPMultiplier", "-0.25"),
        ):
            with self.subTest(path=path, attribute=attribute):
                candidate = deepcopy(root)
                element = candidate.find(path)
                if attribute is None:
                    element.text = value
                else:
                    element.set(attribute, value)
                self.assertFalse(schema.is_valid(candidate))

    def test_hero_starting_equipment_respects_profile_and_flexible_slot(self):
        schema, root = load_model("entities/heroes.xml")
        candidate = deepcopy(root)
        candidate.find("Hero[@id='MAGE']/StartingEquipment/Item").set(
            "slot", "SideWeapon"
        )
        self.assertFalse(schema.is_valid(candidate))

        candidate = deepcopy(root)
        equipment = candidate.find("Hero[@id='ADVENTURER']/StartingEquipment")
        ET.SubElement(equipment, "Item", ref="TestWeapon", slot="SideWeapon")
        ET.SubElement(equipment, "Item", ref="TestArtifact", slot="Artifact3")
        self.assertFalse(schema.is_valid(candidate))
        equipment.remove(equipment[-1])
        self.assertTrue(schema.is_valid(candidate))

    def test_hero_unlocks_and_structured_fields(self):
        schema, root = load_model("entities/heroes.xml")
        schema.validate(root)
        self.assertEqual(
            [
                hero.get("id")
                for hero in root.findall("Hero")
                if hero.get("unlockedByDefault") == "true"
            ],
            ["ADVENTURER"],
        )
        self.assertFalse(list(root.iter("UnlockConditions")))
        for element in root.iter():
            with self.subTest(element=element.tag):
                if element.text and element.text.strip():
                    self.assertRegex(element.text.strip(), r"^-?\d+(\.\d+)?$")
                for name, value in element.attrib.items():
                    if name != SCHEMA_LOCATION:
                        self.assertRegex(value, r"^[A-Za-z0-9_.-]+$")

    def test_hero_attack_means_match_declared_stats(self):
        _, root = load_model("entities/heroes.xml")
        means = root.find("AttackMeans")
        targets = {target.get("id"): target for target in means.findall("Target")}
        critical_multiplier = Decimal(
            root.find("CombatRules/Damage").get("criticalMultiplier")
        )
        for attacker in means.findall("Attacker"):
            hero = root.find(f"Hero[@id='{attacker.get('id')}']")
            stats = hero.find("Stats")
            damage_min = int(stats.findtext("DamageMin"))
            damage_max = int(stats.findtext("DamageMax"))
            accuracy = int(stats.findtext("Accuracy"))
            crit_chance = Decimal(stats.findtext("CritChance")) / 100
            for expected in attacker.findall("Against"):
                with self.subTest(hero=hero.get("id"), target=expected.get("target")):
                    target = targets[expected.get("target")]
                    hit_chance = (
                        Decimal(max(0, min(100, accuracy - int(target.get("dodge")))))
                        / 100
                    )
                    soak = int(target.get("soak"))
                    damage_sum = Decimal(0)
                    for damage in range(damage_min, damage_max + 1):
                        critical = int(
                            (Decimal(damage) * critical_multiplier).to_integral_value(
                                rounding=ROUND_CEILING
                            )
                        )
                        damage_sum += (1 - crit_chance) * max(0, damage - soak)
                        damage_sum += crit_chance * max(0, critical - soak)
                    mean = damage_sum / (damage_max - damage_min + 1) * hit_chance
                    self.assertEqual(
                        mean.quantize(Decimal("0.01"), rounding=ROUND_HALF_UP),
                        Decimal(expected.get("mean")),
                    )

    def test_hero_initiative_and_potion_acceptance_values(self):
        _, root = load_model("entities/heroes.xml")
        odds = root.find("AcceptanceChecks/InitiativeOdds")
        first = root.find(f"Hero[@id='{odds.get('first')}']")
        second = root.find(f"Hero[@id='{odds.get('second')}']")
        first_speed = int(first.findtext("Stats/Speed"))
        second_speed = int(second.findtext("Stats/Speed"))
        self.assertEqual(
            first_speed + int(odds.get("firstDie")), int(odds.get("firstInitiative"))
        )
        self.assertEqual(
            second_speed + int(odds.get("secondDie")), int(odds.get("secondInitiative"))
        )
        sides = int(root.find("CombatRules/Initiative").get("dieSides"))
        wins = sum(
            (
                Decimal(1)
                if first_speed + a > second_speed + b
                else (
                    Decimal("0.5")
                    if first_speed + a == second_speed + b
                    else Decimal(0)
                )
            )
            for a in range(1, sides + 1)
            for b in range(1, sides + 1)
        )
        percent = wins * 100 / (sides * sides)
        self.assertEqual(
            percent.quantize(Decimal("0.01"), rounding=ROUND_HALF_UP),
            Decimal(odds.get("firstBeforeSecondChance")),
        )
        potion = root.find("Hero[@id='ALCHEMIST']/Ability/HealingPotion")
        check = root.find("AcceptanceChecks/Potion")
        healing = Decimal(check.get("targetMaxHP")) * Decimal(
            potion.get("maxHPMultiplier")
        )
        self.assertEqual(
            int(healing.to_integral_value(rounding=ROUND_HALF_UP)),
            int(check.get("expectedHealing")),
        )

    def test_duplicate_ids(self):
        schema, root = load_model("damage_types.xml")
        root.append(deepcopy(root[0]))
        self.assertFalse(schema.is_valid(root))


if __name__ == "__main__":
    unittest.main()
