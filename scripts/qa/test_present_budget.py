from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).parent / "perf"))
from present_budget import summarize


def block(elapsed, over60=0, over45=0, p99=16.5, failures=0):
    return (f"[ImperiumFrame] n=240 frame_ms p50=16.50 p95=16.50 p99={p99} max=40.00 "
            f"present_call_ms p50=0.10 p95=0.10 p99=0.10 over25=0 resize=0 resizeFail=0 "
            f"presentFail={failures} elapsed_ms={elapsed} over60={over60} over45={over45}")


class PresentBudgetTest(unittest.TestCase):
    def test_wall_time_not_average_of_block_rates(self):
        result = summarize([block(4000), block(8000, 50, 9, 33.3, 1)])
        self.assertEqual(result["present_fps_wall"], 40)
        self.assertEqual(result["intervals_over_45_fps_budget"], 9)
        self.assertEqual(result["intervals_over_60_fps_budget"], 50)
        self.assertEqual(result["worst_block_p99_ms"], 33.3)
        self.assertEqual(result["failed_presents"], 1)

    def test_discard_loading(self):
        self.assertEqual(summarize([block(8000), block(4000)], 1)["present_fps_wall"], 60)

    def test_rejects_old_or_impossible_trace(self):
        for lines in ([block(4000).split(" elapsed_ms")[0]], [block(4000, 5, 6)], []):
            with self.subTest(lines=lines), self.assertRaises(ValueError):
                summarize(lines)
