from copy import deepcopy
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

    def test_weapon_requires_damage_type(self):
        schema, root = load_model("items/items.xml")
        weapon = root.find("Item[@type='Weapon']")
        del weapon.attrib["damageType"]
        self.assertFalse(schema.is_valid(root))

    def test_non_weapon_rejects_damage_type(self):
        schema, root = load_model("items/items.xml")
        root.find("Item[@type='Treasure']").set("damageType", "Cut")
        self.assertFalse(schema.is_valid(root))

    def test_unknown_item_type_is_rejected(self):
        schema, root = load_model("items/items.xml")
        root.find("Item[@type='Treasure']").set("type", "Unknown")
        self.assertFalse(schema.is_valid(root))

    def test_stats_damage_range_assertion(self):
        schema, root = load_model("entities/ennemies.xml")
        root.find("Defaults/Stats/DamageMin").text = "100"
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
                stats = candidate.find("Defaults/Stats")
                if field == "DamageMax":
                    stats.remove(stats.find("DamageMin"))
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
        schema, root = load_model("entities/ennemies.xml")
        stats = root.find("Defaults/Stats")
        ET.SubElement(stats, "HPMultiplier").text = "0.1"
        ET.SubElement(stats, "DamageMultiplier").text = "0.2"
        schema.validate(root)
        stats.find("RegenValue").text = "100"
        self.assertFalse(schema.is_valid(root))

    def test_standard_tier_assertion(self):
        schema, root = load_model("tier.xml")
        root.find("Tier[@id='Standard']").set("hp", "2")
        self.assertFalse(schema.is_valid(root))

    def test_duplicate_modifier_assertion(self):
        schema, root = load_model("entities/ennemies.xml")
        modifiers = root.find("Enemy/Modifiers")
        modifiers.append(deepcopy(modifiers[0]))
        self.assertFalse(schema.is_valid(root))

    def test_unlock_conditions(self):
        common = (MODELS / "schema/common.xsd").as_uri()
        schema = xmlschema.XMLSchema11(
            '<xs:schema xmlns:xs="http://www.w3.org/2001/XMLSchema" version="1.1">'
            f'<xs:include schemaLocation="{common}"/>'
            '<xs:element name="UnlockConditions" type="ConditionGroupType"/>'
            "</xs:schema>"
        )
        for path in ("entities/heroes.xml", "traits.xml"):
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
        root.find("Class").set("equipmentProfile", "MISSING")
        self.assertFalse(schema.is_valid(root))

    def test_duplicate_ids(self):
        schema, root = load_model("damage_types.xml")
        root.append(deepcopy(root[0]))
        self.assertFalse(schema.is_valid(root))


if __name__ == "__main__":
    unittest.main()
