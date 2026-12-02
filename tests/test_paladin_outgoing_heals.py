import unittest

from tests.lua_test_runner import run_lua_test


class PaladinOutgoingHealingTests(unittest.TestCase):
    def test_forever_outgoing_heals(self):
        result = run_lua_test("paladin_outgoing_heals.lua")
        self.assertEqual(result.returncode, 0, result.stderr or result.stdout)
