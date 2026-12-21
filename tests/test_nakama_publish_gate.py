import importlib.util
import io
import json
from pathlib import Path
import unittest
from unittest import mock
from urllib.error import HTTPError, URLError


path = Path(__file__).resolve().parents[1] / ".github/scripts/wait_nakama.py"
spec = importlib.util.spec_from_file_location("wait_nakama", path)
gate = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gate)


class NakamaPublishGateTests(unittest.TestCase):
    def check_error(self, status, body):
        response = HTTPError("https://example.invalid", status, "", {}, io.BytesIO(json.dumps(body).encode()))
        with mock.patch.object(gate.request, "build_opener") as factory:
            factory.return_value.open.side_effect = response
            result = gate.check_server("https://example.invalid", "key", "bas7-v3.5")
            sent = factory.return_value.open.call_args.args[0]
            self.assertEqual(json.loads(sent.data)["vars"]["bas7"], "bas7-v3.5")
            return result

    def test_only_provider_rejection_confirms_compatibility(self):
        self.assertTrue(self.check_error(401, {"code": 16, "message": "Invalid itch.io credential"}))
        self.assertFalse(self.check_error(400, {"code": 9, "message": "Mettez à jour le client Blades & Sorcery."}))
        self.assertFalse(self.check_error(503, {"code": 14, "message": "itch.io verification unavailable"}))
        self.assertFalse(self.check_error(401, {"code": 16, "message": "Other error"}))

    def test_invalid_key_or_accepted_fake_credential_fails(self):
        with self.assertRaises(RuntimeError):
            self.check_error(401, {"code": 16, "message": "Server key invalid"})
        with mock.patch.object(gate.request, "build_opener"):
            with self.assertRaises(RuntimeError):
                gate.check_server("https://example.invalid", "key", "bas7-v3.5")

    def test_network_failure_retries(self):
        with mock.patch.object(gate.request, "build_opener") as factory:
            factory.return_value.open.side_effect = URLError("unavailable")
            self.assertFalse(gate.check_server("https://example.invalid", "key", "bas7-v3.5"))


if __name__ == "__main__":
    unittest.main()
