"""Compare one interleaved Release A/B capture. No network or device access."""
import argparse
import csv
import json
import math
import statistics as stats
from pathlib import Path

FIXED = (
    '设备 系统 输入标识 编码 位深 色彩 分辨率 帧率 方向 尺寸 安全区 主题 字体比例 亮度 '
    '刷新率 音量 热状态 网络 弹幕数 显示数 预热秒 采样秒'
).split()
METRICS = {'CPU': 'CPU %', 'GPU': '整机 GPU %', 'footprintMiB': 'footprint MiB',
           '丢帧': '丢帧', '卡顿': '卡顿', '音画偏移ms': '音画偏移绝对值 ms', '能耗': '能耗'}
TIMINGS = ('首帧ms', '定位ms')
MISSING = ('', '-', '未测', 'unknown', 'n/a')
REQUIRED = set(FIXED + '构建 轮次 后端 传输 回退 原始记录'.split())


class EvidenceError(ValueError):
    """Messages are safe to display without device data."""


def number(s, *, signed=False):
    if isinstance(s, bool):
        raise EvidenceError('布尔值不能作为测量值')
    try:
        x = float(s)
    except (ValueError, TypeError):
        raise EvidenceError('无效数值') from None
    if not math.isfinite(x) or (not signed and x < 0):
        raise EvidenceError('无效数值范围')
    return x


def p95(samples):
    if len(samples) >= 30:
        return sorted(samples)[math.ceil(.95 * len(samples)) - 1]


def capture(path, warm, duration):
    """Import the existing DVT 1 Hz app/GPU JSONL. Never use CA FPS as video FPS."""
    samples = {'CPU': [], 'GPU': [], 'footprintMiB': []}
    pids = set()
    with path.open(encoding='utf-8-sig') as stream:
        for line in stream:
            entry = json.loads(line)
            if not isinstance(entry, dict):
                raise EvidenceError('无效采样行')
            kind = entry.get('kind')
            if kind not in ('app', 'gpu'):
                continue
            time = number(entry.get('t'))
            if not warm <= time < warm + duration:
                continue
            if kind == 'app':
                pids.add(number(entry.get('pid')))
                samples['CPU'].append((time, number(entry.get('cpuUsage'))))
                mem = number(entry.get('physFootprint')) / (1024 ** 2)
                samples['footprintMiB'].append((time, mem))
            else:
                gpu = number(entry.get('Device Utilization %'))
                if gpu > 100:
                    raise EvidenceError('GPU 占用超过 100%')
                samples['GPU'].append((time, gpu))
    if len(pids) != 1:
        raise EvidenceError('进程发生切换或缺少进程样本')
    result = {}
    for key, series in samples.items():
        if not duration * .8 <= len(series) <= duration * 1.2:
            raise EvidenceError(f'{key} 采样时长或频率不符')
        times = [warm] + [t for t, _ in series] + [warm + duration]
        if any(b - a > 5 for a, b in zip(times, times[1:])) or any(
                b[0] <= a[0] for a, b in zip(series, series[1:])):
            raise EvidenceError(f'{key} 时间戳重复、乱序或中断超过 5 秒')
        result[key] = stats.fmean(x for _, x in series)
    return result


def load_rows(file, builds, raw):
    """Reject an entire unbalanced experiment instead of picking favorable rounds."""
    with file.open(encoding='utf-8-sig', newline='') as stream:
        reader = csv.DictReader(stream)
        if not reader.fieldnames or not REQUIRED.issubset(reader.fieldnames):
            raise EvidenceError('缺少基准模板中的必要列')
        if len(set(reader.fieldnames)) != len(reader.fieldnames):
            raise EvidenceError('列名重复')
        rows = []
        sources = set()
        for line, row in enumerate(reader, 2):
            try:
                if None in row or None in row.values():
                    raise EvidenceError('CSV 列数不一致')
                row = {k: v.strip() for k, v in row.items()}
                if row['构建'] not in builds:
                    raise EvidenceError('需单独保存其他场景或参考构建')
                if any(row[k].lower() in MISSING for k in REQUIRED):
                    raise EvidenceError('缺少控制条件或轨道证据')
                if row['回退'].lower() not in ('0', '否', '无', 'false'):
                    raise EvidenceError('发生回退或回退状态未确认')
                warm, duration = number(row['预热秒']), number(row['采样秒'])
                if warm < 30 or duration < 120:
                    raise EvidenceError('预热不足 30 秒或稳态采样不足 120 秒')
                if int(row['显示数']) < 0 or int(row['显示数']) > int(row['弹幕数']):
                    raise EvidenceError('弹幕显示计数无效')
                # One distinct file or anonymized capture ID per run.
                source = row['原始记录']
                if raw:
                    source = (file.parent / source).resolve()
                    if not source.is_relative_to(file.parent.resolve()) or source.suffix != '.jsonl':
                        raise EvidenceError('原始记录须为表格目录内的 JSONL 相对路径')
                    row.update(capture(source, warm, duration))
                if source in sources:
                    raise EvidenceError('重复引用同一原始记录')
                sources.add(source)
                for k in METRICS:
                    v = row.get(k, '')
                    row[k] = (None if str(v).lower() in MISSING
                              else abs(number(v, signed=k == '音画偏移ms')))
                if row['GPU'] is not None and row['GPU'] > 100:
                    raise EvidenceError('整机 GPU 超出范围')
                for k in TIMINGS:
                    v = row.get(k, '')
                    row[k] = [] if v.lower() in MISSING else [number(s) for s in v.split('|')]
            except (OSError, ValueError, TypeError) as e:
                # Never include a device id, local path or raw sample in the report.
                why = str(e) if isinstance(e, EvidenceError) else '采样或数值格式错误'
                raise EvidenceError(f'第 {line} 行，{why}') from None
            rows.append(row)
    return rows


def compare(rows, builds):
    if builds[0] == builds[1] or len(rows) < 6 or len(rows) % 2:
        raise EvidenceError('需要两个不同构建，至少 3 个完整轮次')
    for key in FIXED:
        if len({r[key] for r in rows}) != 1:
            raise EvidenceError(f'对照条件不一致，检查「{key}」')
    seen = set()
    first = set()
    for i in range(0, len(rows), 2):
        a, b = rows[i:i + 2]
        if a['轮次'] != b['轮次'] or a['轮次'] in seen or a['构建'] == b['构建']:
            raise EvidenceError(f'第 {i // 2 + 1} 对记录没有配对')
        first.add(a['构建'])
        seen.add(a['轮次'])
    if len(first) != 2:
        raise EvidenceError('未交错顺序，需包含 AB 和 BA')
    groups = [[r for r in rows if r['构建'] == build] for build in builds]
    for group in groups:
        if len({(r['后端'], r['传输']) for r in group}) > 1:
            raise EvidenceError('同一构建中后端或传输切换')
    result = [f'{len(seen)} 轮，按采集顺序列出。变化以基准为分母，负数表示下降。']

    def delta(a, b):
        if a is None or b is None or a == 0:
            return '不判断'
        return f'{(b / a - 1) * 100:+.2f}%'

    for key, name in METRICS.items():
        series = [[r[key] for r in group] for group in groups]
        if any(None in s for s in series):
            result.append(f'{name}  未测或数据不完整')
            continue
        medians = [stats.median(s) for s in series]
        overlap = max(map(min, series)) <= min(map(max, series))
        result.append(f'{name}  中位数变化 {delta(*medians)}' + (
            '，区间重叠' if overlap else ''))
        for role, values, median in zip(('基准', '候选'), series, medians):
            rounds = ' / '.join(f'{x:.2f}' for x in values)
            result.append(f'  {role} {rounds}  中位数 {median:.2f}  '
                          f'范围 {min(values):.2f}–{max(values):.2f}')
    for key in TIMINGS:
        a, b = [[t for row in group for t in row[key]] for group in groups]
        va, vb = p95(a), p95(b)
        label = f'{key} P95  样本 {len(a)} / {len(b)}'
        if va is None or vb is None:
            result.append(label + '，任一组不足 30 次，不判断')
        else:
            result.append(f'{label}  {va:.2f} → {vb:.2f}  {delta(va, vb)}')
    result.append('仅比较同口径数据。区间重叠时增加轮次，实际 HDR、热状态及掉帧仍需独立验证。')
    return '\n'.join(result)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('file', type=Path, help='一个测试场景的 performance.csv，按采集先后排列')
    parser.add_argument('baseline', help='基准构建标识')
    parser.add_argument('candidate', help='候选构建标识')
    parser.add_argument('--raw', action='store_true',
                        help='从原始记录列的 DVT 1 Hz samples.jsonl 计算 CPU、GPU 和 physFootprint')
    args = parser.parse_args()
    builds = (args.baseline, args.candidate)
    try:
        print(compare(load_rows(args.file, builds, args.raw), builds))
    except EvidenceError as error:
        parser.error(str(error))
    except (OSError, UnicodeError, csv.Error):
        parser.error('无法读取 CSV，请检查路径、编码和分隔符')


if __name__ == '__main__':
    main()
