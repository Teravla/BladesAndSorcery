from copy import deepcopy
from pathlib import Path
import unittest
import xml.etree.ElementTree as ET

import xmlschema

MODELS = Path(__file__).resolve().parents[1] / "models"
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

    def test_standard_tier_assertion(self):
        schema, root = load_model("tier.xml")
        root.find("Tier[@id='Standard']").set("hp", "2")
        self.assertFalse(schema.is_valid(root))

    def test_duplicate_modifier_assertion(self):
        schema, root = load_model("entities/ennemies.xml")
        modifiers = root.find("Enemy/Modifiers")
        modifiers.append(deepcopy(modifiers[0]))
        self.assertFalse(schema.is_valid(root))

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
