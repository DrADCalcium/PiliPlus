"""Export the original feature checklist, settings and A/B log without user data."""
import argparse
import csv
from pathlib import Path
import re
import subprocess

ROOT = Path(__file__).resolve().parents[1]
BASE = '1d57bf45c4f03ff6b4901433bb3f2ca8a7c406bd'
PLAN = ROOT / 'docs/PiliPlus_iOS播放器独立原生化实施方案.md'
SCOPE = ['lib/plugin/pl_player', 'lib/pages/video', 'lib/pages/live_room',
         'lib/pages/danmaku', 'lib/pages/setting', 'lib/services/audio_session.dart']


def git(*args):
    return subprocess.check_output(['git', *args], cwd=ROOT).decode('utf-8')


def table(folder, name, header, rows):
    # Never overwrite a device record when regenerating the inventory.
    with (folder / (name + '.csv')).open('x', encoding='utf-8-sig', newline='') as stream:
        writer = csv.writer(stream)
        writer.writerow(header.split())
        writer.writerows(rows)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('output', type=Path)
    folder = parser.parse_args().output
    folder.mkdir(parents=True, exist_ok=True)
    cases = re.findall(r'^\| (F\d\d) \| (.*?) \| (.*?) \|$', PLAN.read_text(encoding='utf-8'), re.M)
    assert [r[0] for r in cases] == [f'F{i:02}' for i in range(1, 19)]
    table(folder, 'features', 'ID 入口及输入 操作与预期 检查类别 初始偏好 基线图或录屏 新图或录屏 测试编号 状态 说明',
          ([key, label, expected, variant, '', '', '', '', '待验', '']
           for key, label, expected in cases for variant in ['正向', '取消', '条件隐藏或禁用', '返回恢复']))
    refs = []
    for line in git('grep', '-nE', r'(Pref|SettingBoxKey|BottomControlType|VideoFitType|FullScreenMode)\.',
                    BASE, '--', *SCOPE).splitlines():
        _, path, num, code = line.split(':', 3)
        if not path.endswith('.dart'):
            continue
        for key in re.findall(r'\b(?:Pref|SettingBoxKey|BottomControlType|VideoFitType|FullScreenMode)\.\w+', code):
            refs.append((key, path, num, BASE))
    table(folder, 'preferences', '键或入口 源文件 行 基准', sorted(set(refs)))
    table(folder, 'performance',
          '设备 系统 构建 轮次 输入标识 编码 位深 色彩 分辨率 帧率 方向 尺寸 安全区 主题 字体比例 亮度 '
          '刷新率 音量 热状态 网络 弹幕数 显示数 后端 传输 回退 首帧ms 定位ms CPU GPU footprintMiB '
          '丢帧 卡顿 音画偏移ms 能耗 预热秒 采样秒 原始记录', [])
    print(f'{len(cases)} features, {len(refs)} source references')


if __name__ == '__main__':
    main()
