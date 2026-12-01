# Comparing herd memory usage

`bench-herd-memory.py` runs prebuilt binaries directly, one process at a time.
It requires Python 3 and macOS or Linux. It measures peak resident set size
(RSS), not macOS memory footprint; those measurements are not interchangeable.
Each run gets its own `wait4` resource usage, so peaks do not accumulate across
earlier children. Wall time includes process startup and polling (about 10 ms
resolution); use substantial cases for timing comparisons.

On macOS, `--macos-footprint` additionally uses `/usr/bin/time -l` to collect
peak memory footprint and RSS from its per-run `.time` file. This may require
running outside a sandbox that blocks the necessary system calls. The report
then includes both memory metrics. Use `--graph caption --outcomereads true`
to restrict an experiment to the configuration in PR #2130's table.
For older binaries without the caption option, set
`"supports_showfinalstate": false` in their variant entry. The flag is then
omitted; caption-mode output differences from newer binaries are expected.

Build each revision with `opam exec --switch=herd -- make -j2`, then copy its
`_build/default/herd/herd.exe` to a separate, stable path. Do not benchmark a
Dune or opam launcher: that includes build/launcher overhead. Use the same
compiler, build profile, library files, test files and OCaml runtime settings
for every variant. Put revision IDs and the optimization being tested in names.

Create a JSON manifest, for example `/tmp/memory-bench.json`:

```json
{
  "libdir": "/Users/paurui01/code/herdtools7/herd/libdir",
  "variants": [
    {"name": "a1841041-baseline", "binary": "/tmp/herd-baseline"},
    {"name": "capture-show-only", "binary": "/tmp/herd-capture-show"}
  ],
  "cases": [
    {"name": "branches", "test": "/Users/paurui01/code/herdtools7/herd/tests/other/final-state.t/Branches.litmus"},
    {"name": "L058", "test": "/Users/paurui01/code/herdtools7/herd/tests/instructions/AArch64/L058.litmus"}
  ]
}
```

Paths resolve relative to the manifest. Optional top-level `args` and per-case
`args` arrays supply identical model/configuration options to all variants,
for example `["-variant", "vmsa", "-model", "/absolute/path/model.cat"]`.
Use unique variant and case names. Do not put graph/output, early-stop, viewer,
or timing options in these arrays: the harness owns graph output and projection
settings and is intended to explore complete executions. Model/configuration
paths in arguments should be absolute. Verify catalogue-specific configurations
against their shelf or CI configuration before adding cases.

```sh
python3 tools/bench-herd-memory.py /tmp/memory-bench.json \
  --output /tmp/memory-results --repeat 5 --timeout 120 --seed 42
```

The output directory must be new. Jobs are shuffled reproducibly to reduce
systematic ordering bias. There is no warmup: each sample uses a fresh process;
inspect the range across repeats for cache or machine-load effects.

Six modes isolate the relevant costs: no graph output, graphs without captions,
and graphs with captions, each with `outcomereads` false and true. All select
`-show all` without a graph-count limit, including the no-output mode: this
exercises the current buffering even when the CLI callback does nothing.

Results include:

- `report.md`: readable comparison table with median/range, memory and runtime
  ratios against the first variant, output equality and failed runs.
- `metadata.json`: resolved inputs, binary/test SHA256s, platform, runtime
  environment and harness settings. Preserve the model/library tree separately
  with the experiment: its contents are not snapshotted by this harness.
- `runs.jsonl`: flushed after each run, with command, exit status, timeout,
  peak RSS in bytes, wall/user/system seconds and stdout size/hash.
- Numbered `.stdout` and `.stderr` files: DOT and textual output go to disk,
  avoiding an in-memory capture in the measurement harness.
- `summary.json`: minimum, median and maximum for successful samples, plus
  output equality across variants and repeats within each case/mode.

Read an existing experiment, or select a different baseline, with:

```sh
python3 tools/bench_herd_memory_report.py /tmp/memory-results
python3 tools/bench_herd_memory_report.py /tmp/memory-results --baseline capture-show-only
```

Redirect this output to a Markdown file to save a report. Comparisons use the
variants within one experiment so that inputs and settings are shared.

Only textual `Time ` lines are excluded from output hashes. Differences in
execution counts, ordering, states and DOT therefore fail the equality check.
Exit status is nonzero on a failed/timed-out run or output mismatch; failed
samples are excluded from medians and counted explicitly. Equality is a
regression check, not an independent proof of model correctness. Inspect stderr
for warnings as well. A timeout kills the process group; its RSS is a partial
measurement and must not be compared as a successful result.

Start with the small caption fixtures as correctness checks, then include the
PR's high-retention BPF tests, L058, and configured VMSA cases. Keep expensive
cases such as Sc04 in a separate manifest with an explicit time budget.
Compare median RSS ratios against the baseline separately for each mode; do
not combine modes into one average. Test one optimization at a time before
measuring combinations. Forcing lazy output can trade retained interpreter
state for allocated relations, so measure both RSS and CPU time.
