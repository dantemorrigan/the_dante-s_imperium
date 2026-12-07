"""Regression tests for the fixture controller; no game or network needed."""
from argparse import Namespace
from pathlib import Path
import tempfile
import unittest

from imperium_qa import SCENARIOS, inspect_stress, qa_options


class StressScenarioTest(unittest.TestCase):
    def options(self, scenario=None, spawn=None, speed=None, at=None):
        return qa_options(Namespace(qa_scenario=scenario, qa_spawn=spawn, qa_speed=speed, qa_at=at))

    def test_all_presets_fit_limits(self):
        for name, spec in SCENARIOS.items():
            with self.subTest(name=name):
                self.assertEqual(len(self.options(name)), len(spec) * 3)
                self.assertLessEqual(len(spec), 4)
                self.assertLessEqual(sum(n for _, n in spec), 128)

    def test_boundary_inputs(self):
        self.assertIn("128", self.options(spawn=[("ChinaTankBattleMaster", "128")], at=1800))
        self.assertEqual(self.options("minimum", speed=4, at=0)[-4:],
                         ["-imperiumQaSpeed", "4", "-imperiumQaAt", "0"])
        for request in ([("Tank", "0")], [("Tank", "129")], [("Tank", "128"), ("Inf", "1")],
                        [("Tank", "1")] * 5, [("Tank;bad", "1")], [("Tank", "-1")]):
            with self.subTest(request=request), self.assertRaises(ValueError):
                self.options(spawn=request)
        for t in (-1, 1801):
            with self.assertRaises(ValueError):
                self.options("minimum", at=t)
        with self.assertRaises(ValueError):
            self.options("minimum", spawn=[("Tank", "1")])

    def test_actual_evidence_required(self):
        ready = "[ImperiumQA] Offline skirmish speed requested: 4x.\n"
        tick = "[ImperiumQA] Applying spawn fixture on simulation tick 60.\n"
        row = "[ImperiumQA] ChinaTankBattleMaster player 0: spawned 1/1.\n"
        exit_ok = "INFO: GameMain() returned with code 0\n"
        with tempfile.TemporaryDirectory() as d:
            log = Path(d) / "engine.log"
            def inspect(value):
                log.write_text(value)
                return inspect_stress(log, "minimum", 1, 2, 4)
            self.assertTrue(inspect(ready + tick + row + exit_ok)["pass"])
            for sample in (exit_ok, ready + tick + exit_ok, ready + tick + row,
                           ready + tick + tick + row + exit_ok,
                           ready + tick + row.replace("1/1", "0/1") + exit_ok,
                           ready + tick.replace("60", "61") + row + exit_ok,
                           ready + tick + row + "Segmentation fault\n" + exit_ok):
                with self.subTest(sample=sample):
                    self.assertFalse(inspect(sample)["pass"])


if __name__ == "__main__":
    unittest.main()
