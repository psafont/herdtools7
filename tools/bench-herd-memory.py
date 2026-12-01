#!/usr/bin/env python3
"""Compare prebuilt herd binaries; see bench-herd-memory.md."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import random
import signal
import statistics
import subprocess
import time


def digest(path):
    h = hashlib.sha256()
    with open(path, 'rb') as src:
        for block in iter(lambda: src.read(1024 * 1024), b''):
            h.update(block)
    return h.hexdigest()


def output_digest(path):
    h = hashlib.sha256()
    with open(path, 'rb') as src:
        for line in src:
            # herd's timing line is deliberately nondeterministic.
            if not line.startswith(b'Time '):
                h.update(line)
    return h.hexdigest()


def measure(command, prefix, timeout, footprint=False):
    measurement = Path(str(prefix) + '.time')
    if footprint:
        command = ['/usr/bin/time', '-l', '-o', str(measurement), *command]
    start = time.monotonic()
    expired = False
    with open(str(prefix) + '.stdout', 'wb') as out, open(str(prefix) + '.stderr', 'wb') as err:
        proc = subprocess.Popen(command, stdout=out, stderr=err, start_new_session=True)
        while True:
            pid, status, usage = os.wait4(proc.pid, os.WNOHANG)
            if pid:
                break
            if time.monotonic() - start > timeout:
                expired = True
                os.killpg(proc.pid, signal.SIGKILL)
                _, status, usage = os.wait4(proc.pid, 0)
                break
            time.sleep(0.01)
        proc.returncode = os.waitstatus_to_exitcode(status)
    result = dict(exit_code=proc.returncode, timeout=expired,
                wall_s=time.monotonic() - start,
                user_s=usage.ru_utime, system_s=usage.ru_stime,
                peak_rss_bytes=usage.ru_maxrss * (1 if platform.system() == 'Darwin' else 1024),
                output_sha256=output_digest(str(prefix) + '.stdout'),
                stdout_bytes=Path(str(prefix) + '.stdout').stat().st_size)
    if footprint:
        metrics = {}
        for line in measurement.read_text().splitlines():
            words = line.split()
            if words and words[0].isdigit():
                metrics[' '.join(words[1:])] = int(words[0])
        result['peak_footprint_bytes'] = metrics.get('peak memory footprint')
        result['peak_rss_bytes'] = metrics.get('maximum resident set size')
        if not expired and proc.returncode == 0 and (
                result['peak_footprint_bytes'] is None or result['peak_rss_bytes'] is None):
            raise RuntimeError(f'Missing memory metrics in {measurement}')
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('manifest', type=Path)
    parser.add_argument('--output', required=True, type=Path)
    parser.add_argument('--repeat', type=int, default=3)
    parser.add_argument('--timeout', type=float, default=60)
    parser.add_argument('--seed', type=int, default=0)
    parser.add_argument('--macos-footprint', action='store_true')
    parser.add_argument('--graph', choices=['none', 'plain', 'caption'])
    parser.add_argument('--outcomereads', choices=['false', 'true'])
    args = parser.parse_args()
    if args.repeat < 1 or args.timeout <= 0:
        parser.error('repeat and timeout must be positive')
    if args.macos_footprint and platform.system() != 'Darwin':
        parser.error('--macos-footprint requires macOS')
    config = json.loads(args.manifest.read_text())
    root = args.manifest.resolve().parent
    def resolve(p):
        return str((root / p).resolve())
    variants = config['variants']
    cases = config['cases']
    for label, entries in (('variants', variants), ('cases', cases)):
        names = [entry['name'] for entry in entries]
        if not names or len(names) != len(set(names)):
            parser.error(f'{label} must be nonempty and have unique names')
    for variant in variants:
        variant['binary'] = resolve(variant['binary'])
        variant['binary_sha256'] = digest(variant['binary'])
    for case in cases:
        case['test'] = resolve(case['test'])
        case['test_sha256'] = digest(case['test'])
    libdir = resolve(config['libdir'])
    # mkdir without exist_ok prevents silently overwriting an earlier experiment.
    args.output.mkdir(parents=True)
    metadata = dict(config=config, platform=platform.platform(),
                    environment=dict(os.environ), settings=vars(args).copy())
    # Record only runtime-relevant environment, avoiding credentials.
    metadata['environment'] = {k: v for k, v in os.environ.items()
                               if k.startswith(('OCAML', 'CAML', 'HERD'))}
    metadata['settings'] = {k: str(v) if isinstance(v, Path) else v
                            for k, v in metadata['settings'].items()}
    (args.output / 'metadata.json').write_text(json.dumps(metadata, indent=2) + '\n')
    modes = [(graph, reads) for graph in ('none', 'plain', 'caption') for reads in (False, True)]
    modes = [(g, r) for g, r in modes if (args.graph is None or args.graph == g)
             and (args.outcomereads is None or (args.outcomereads == 'true') == r)]
    jobs = [(v, c, g, r, repeat) for repeat in range(args.repeat)
            for c in range(len(cases)) for g, r in modes for v in range(len(variants))]
    random.Random(args.seed).shuffle(jobs)
    records = []
    with (args.output / 'runs.jsonl').open('w') as log:
        for index, (v, c, graph, reads, repeat) in enumerate(jobs):
            variant, case = variants[v], cases[c]
            command = [variant['binary'], '-set-libdir', libdir,
                       *config.get('args', []), *case.get('args', []), case['test'],
                       '-show', 'all', '-outcomereads', str(reads).lower()]
            if variant.get('supports_showfinalstate', True):
                command += ['-showfinalstate', str(graph == 'caption').lower()]
            if graph != 'none':
                command += ['-o', '-']
            prefix = args.output / f'{index:05d}'
            result = measure(command, prefix, args.timeout, args.macos_footprint)
            result.update(variant=variant['name'], case=case['name'], graph=graph,
                          outcomereads=reads, repeat=repeat, command=command,
                          artifacts=str(prefix))
            records.append(result)
            log.write(json.dumps(result) + '\n')
            log.flush()
            print(f"{index + 1}/{len(jobs)} {variant['name']} {case['name']} {graph} reads={reads}: "
                  f"{(result['peak_rss_bytes'] or 0) / 2**20:.2f} MiB RSS, {result['wall_s']:.3f}s, "
                  f"exit={result['exit_code']}", flush=True)
    summary = []
    failed = False
    for c in cases:
        for graph, reads in modes:
            group = [r for r in records if r['case'] == c['name'] and
                     r['graph'] == graph and r['outcomereads'] == reads]
            good = [r for r in group if r['exit_code'] == 0 and not r['timeout']]
            equivalent = len(good) == len(group) and len({r['output_sha256'] for r in good}) == 1
            failed |= not equivalent
            for v in variants:
                samples = [r for r in good if r['variant'] == v['name']]
                row = dict(case=c['name'], graph=graph, outcomereads=reads,
                           variant=v['name'], successful_runs=len(samples),
                           outputs_equal=equivalent)
                for metric in ('peak_rss_bytes', 'peak_footprint_bytes', 'wall_s', 'user_s', 'system_s'):
                    values = [r[metric] for r in samples if r.get(metric) is not None]
                    row[metric] = dict(min=min(values), median=statistics.median(values),
                                       max=max(values)) if values else None
                summary.append(row)
    (args.output / 'summary.json').write_text(json.dumps(summary, indent=2) + '\n')
    from bench_herd_memory_report import render
    (args.output / 'report.md').write_text(render(args.output))
    print(f'Comparison report: {args.output / "report.md"}')
    return 1 if failed else 0


if __name__ == '__main__':
    raise SystemExit(main())
