"""Regression tests for the fixture controller; no game or network needed."""
from argparse import Namespace
from pathlib import Path
import tempfile
import unittest

from imperium_qa import SCENARIOS, compare_live_checkpoints, inspect_stress, qa_options, read_live_checkpoints, run_game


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


class FrontendLaunchTest(unittest.TestCase):
    def test_prepared_frontend_uses_original_movies_and_normal_startup(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            app, base, zh = root / "Game.app", root / "Generals", root / "Zero Hour"
            resources = app / "Contents" / "Resources"
            engine = resources / "bin" / "GeneralsXZH"
            movies = zh / "Data" / "English" / "Movies"
            for directory in (engine.parent, base, movies):
                directory.mkdir(parents=True)
            movie = movies / "EA_LOGO.BIK.bak"
            for asset in (engine, resources / "generalsx.big", base / "INI.big", zh / "INIZH.big",
                          zh / "MapsZH.big", zh / "MusicZH.big", zh / "PatchZH.big", movie):
                asset.touch()

            for frontend in (False, True):
                result = run_game(Namespace(mode="prepare-window", app=app, base=base, zh=zh,
                                            out=root / "results", maps=None, qa_frontend=frontend))
                prepared = Path(result["app"])
                launcher = (prepared / "Contents" / "MacOS" / "play").read_text()
                staged = prepared.parent / "GeneralsZH"
                self.assertEqual("-quickstart" in launcher, not frontend)
                self.assertEqual("-noshellmap" in launcher, not frontend)
                staged_movie = staged / movie.relative_to(zh)
                self.assertEqual(staged_movie.is_symlink(), frontend)
                if frontend:
                    self.assertEqual(staged_movie.resolve(), movie.resolve())
                self.assertTrue((staged / "MusicZH.big").is_symlink())


class LiveCheckpointTest(unittest.TestCase):
    def test_overlap_missing_mismatch_and_duration(self):
        original = ({frame: frame // 100 for frame in range(100, 1901, 100)}, set())
        self.assertTrue(compare_live_checkpoints(original, original, 1)["pass"])
        self.assertFalse(compare_live_checkpoints(original, original, 2)["pass"])
        self.assertEqual(compare_live_checkpoints(original, ({100: 1, 1000: 3}, set()))
                         ["first_different_or_missing_frame"], 200)
        self.assertEqual(compare_live_checkpoints(original, ({100: 1, 200: 7, 1000: 3}, set()))
                         ["first_different_or_missing_frame"], 200)

    def test_long_match_and_shared_gaps(self):
        for rate in (30, 60):
            step = 100 * rate // 30
            data = {n * step: n for n in range(1, 1082)}
            log = (data, set())
            self.assertTrue(compare_live_checkpoints(log, log, 60, rate)["pass"])
            self.assertFalse(compare_live_checkpoints(log, log, 61, rate)["pass"])
            del data[800 * step]
            result = compare_live_checkpoints(log, log, 60, rate)
            self.assertFalse(result["pass"])
            self.assertEqual(result["first_different_or_missing_frame"], 800 * step)
        short = ({50: 1, 100: 2, 150: 3}, set())
        self.assertTrue(compare_live_checkpoints(short, short, interval=50)["pass"])

    def test_conflicting_duplicate(self):
        with tempfile.TemporaryDirectory() as tmp:
            log = Path(tmp) / "game.log"
            log.write_text("[ImperiumNetworkCRC] frame=100 checksum=0000000a\n"
                           "[ImperiumNetworkCRC] frame=100 checksum=0000000b\n")
            self.assertEqual(read_live_checkpoints(log), ({100: 11}, {100}))


if __name__ == "__main__":
    unittest.main()
