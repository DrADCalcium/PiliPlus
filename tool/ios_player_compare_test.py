"""Synthetic records only. No captures, sessions or identifiers leave this test."""
import csv
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

import ios_player_compare as bench


class PlaybackComparison(unittest.TestCase):
    def setUp(self):
        folder = TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.path = Path(folder.name) / 'performance.csv'
        self.builds = ('before', 'after')
        self.rows = []
        for i, build in enumerate(('before', 'after', 'after', 'before', 'before', 'after')):
            row = dict.fromkeys(bench.REQUIRED, 'constant')
            row.update({'构建': build, '轮次': i // 2 + 1, '弹幕数': 200, '显示数': 150,
                        '预热秒': 30, '采样秒': 120, '回退': '否', '原始记录': f'private-{i}.jsonl',
                        '后端': build, '首帧ms': '|'.join(map(str, range(10))),
                        '定位ms': '', 'GPU': [40, 30, 29, 45, 35, 31][i], 'CPU': 0})
            self.rows.append(row)

    def report(self, raw=False):
        with self.path.open('w', encoding='utf-8-sig', newline='') as f:
            writer = csv.DictWriter(f, list(self.rows[0]))
            writer.writeheader()
            writer.writerows(self.rows)
        return bench.compare(bench.load_rows(self.path, self.builds, raw), self.builds)

    def test_interleaved_rounds_missing_metrics_and_p95(self):
        result = self.report()
        self.assertIn('整机 GPU %  中位数变化 -25.00%', result)
        self.assertIn('CPU %  中位数变化 不判断', result)
        self.assertIn('首帧ms P95  样本 30 / 30  9.00', result)
        self.assertIn('定位ms P95  样本 0 / 0', result)
        self.assertIn('丢帧  未测', result)
        self.assertNotIn('private-', result)
        self.assertIsNone(bench.p95(range(29)))
        self.assertEqual(bench.p95(range(30, 0, -1)), 29)

    def test_never_average_bad_pairs(self):
        for key, bad in [('亮度', 'new'), ('后端', 'switch'), ('回退', '是'), ('显示数', 149),
                         ('采样秒', 119), ('轮次', 2), ('原始记录', 'private-0.jsonl'),
                         ('GPU', 'nan'), ('定位ms', '-1'), ('设备', ''), ('预热秒', 10)]:
            with self.subTest(key=key):
                original = self.rows[1][key]
                self.rows[1][key] = bad
                with self.assertRaises(bench.EvidenceError):
                    self.report()
                self.rows[1][key] = original
        self.rows[2], self.rows[3] = self.rows[3], self.rows[2]
        with self.assertRaisesRegex(bench.EvidenceError, '交错'):
            self.report()

    def write_samples(self, end, second_pid=False):
        path = self.path.parent / self.rows[0]['原始记录']
        with path.open('w', encoding='utf-8') as f:
            for t in range(end):
                app = {'kind': 'app', 't': t, 'pid': 2 if second_pid and t == 70 else 1,
                       'physFootprint': 444 * 1024 ** 2, 'cpuUsage': 140 if t < 30 else 24}
                gpu = {'kind': 'gpu', 't': t, 'Device Utilization %': 100 if t < 30 else 42,
                       'CoreAnimationFramesPerSecond': 60}
                print(json.dumps(app), json.dumps(gpu), sep='\n', file=f)
        return path

    def test_raw_capture_ignores_warm_up_and_ca_fps(self):
        path = self.write_samples(150)
        self.assertEqual(bench.capture(path, 30, 120),
                         {'CPU': 24, 'GPU': 42, 'footprintMiB': 444})
        for row in self.rows[1:]:
            (path.parent / row['原始记录']).write_bytes(path.read_bytes())
        self.assertIn('整机 GPU %  中位数变化 +0.00%', self.report(raw=True))
        self.rows[0]['原始记录'] = '../another.jsonl'
        with self.assertRaises(bench.EvidenceError):
            self.report(raw=True)

    def test_capture_rejects_short_window_or_process_switch(self):
        with self.assertRaises(bench.EvidenceError):
            bench.capture(self.write_samples(60), 30, 120)
        with self.assertRaises(bench.EvidenceError):
            bench.capture(self.write_samples(150, True), 30, 120)


if __name__ == '__main__':
    unittest.main()
