#!/usr/bin/env python3
"""Render a benchmark result directory as a Markdown comparison table."""
import argparse
import json
from pathlib import Path


def render(directory, baseline=None):
    metadata = json.loads((directory / 'metadata.json').read_text())
    rows = json.loads((directory / 'summary.json').read_text())
    runs = [json.loads(line) for line in (directory / 'runs.jsonl').read_text().splitlines()]
    variants = metadata['config']['variants']
    baseline = baseline or variants[0]['name']
    if baseline not in {v['name'] for v in variants}:
        raise ValueError(f'Unknown baseline: {baseline}')
    def key(row):
        return row['case'], row['graph'], row['outcomereads']
    bases = {key(r): r for r in rows if r['variant'] == baseline}
    def cell(text):
        return str(text).replace('|', '\\|').replace('\n', ' ')
    lines = ['# Herd memory benchmark', '', f'Baseline: **{cell(baseline)}**. '
             'Ratios are variant / baseline; lower is better.', '',
             'RSS is peak resident memory. Values are medians of successful runs; '
             'ranges show minimum–maximum. Failed runs are excluded.', '',
             '| Case | Graph | Reads | Variant | OK/total | RSS MiB (range) | RSS ratio | Footprint MiB (range) | Footprint ratio | Wall s (range) | Wall ratio | Output |',
             '|---|---|---|---|---:|---:|---:|---:|---:|---:|---:|---|']
    for row in rows:
        base = bases.get(key(row), {})
        samples = [r for r in runs if key(r) == key(row) and r['variant'] == row['variant']]
        def value(metric, scale):
            stats = row.get(metric)
            if stats is None:
                return '—'
            return (f"{stats['median']/scale:.3f} "
                    f"({stats['min']/scale:.3f}–{stats['max']/scale:.3f})")
        def ratio(metric):
            a, b = row.get(metric), base.get(metric)
            if not a or not b or not b['median']:
                return '—'
            return f"{a['median']/b['median']:.3f}×"
        good = [r for r in samples if r['exit_code'] == 0 and not r['timeout']]
        group = [r for r in runs if key(r) == key(row) and
                 r['exit_code'] == 0 and not r['timeout']]
        hashes = {r['output_sha256'] for r in group}
        output = 'MISMATCH' if len(hashes) > 1 else (
            'incomplete' if len(good) != len(samples) or not row['outputs_equal'] else 'equal')
        cells = [row['case'], row['graph'], 'on' if row['outcomereads'] else 'off',
                 row['variant'], f"{len(good)}/{len(samples)}",
                 value('peak_rss_bytes', 2**20), ratio('peak_rss_bytes'),
                 value('peak_footprint_bytes', 2**20), ratio('peak_footprint_bytes'),
                 value('wall_s', 1), ratio('wall_s'), output]
        lines.append('| ' + ' | '.join(map(cell, cells)) + ' |')
    lines += ['', 'Output equality compares all variants and repeats within each case/mode, '
              'excluding textual `Time ` lines.', '', '## Binaries', '']
    for variant in variants:
        lines.append(f"- {cell(variant['name'])}: `{variant['binary_sha256']}`")
    if len({v['binary_sha256'] for v in variants}) < len(variants):
        lines += ['', '**Some variants use identical binaries.** Their differences measure '
                  'run-to-run variation, not an optimization.']
    failures = [r for r in runs if r['timeout'] or r['exit_code'] != 0]
    if failures:
        lines += ['', '## Failed runs', '']
        for run in failures:
            lines.append(f"- {cell(run['variant'])}, {cell(run['case'])}, {run['graph']}, "
                         f"reads={run['outcomereads']}: exit={run['exit_code']}, "
                         f"timeout={run['timeout']}; logs: `{run['artifacts']}.stderr`")
    lines += ['', 'Raw measurements: `runs.jsonl`; configuration: `metadata.json`; '
              'per-run output: numbered `.stdout` and `.stderr` files.', '']
    return '\n'.join(lines)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('directory', type=Path)
    parser.add_argument('--baseline', help='variant name; defaults to the first variant')
    args = parser.parse_args()
    try:
        print(render(args.directory, args.baseline), end='')
    except ValueError as error:
        parser.error(str(error))


if __name__ == '__main__':
    main()
