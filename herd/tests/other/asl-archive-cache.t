Use local archives and minimal generators to exercise the installer offline.

  $ dir='test library/asl-pseudocode'
  $ mkdir -p "$dir" bin isa-test/xhtml regs-test/xhtml
  $ echo notice > isa-test/xhtml/notice.html
  $ echo notice > regs-test/xhtml/notice.html
  $ echo '{}' > Features.json
  $ tar -czf isa-test.tar.gz isa-test
  $ tar -czf regs-test.tar.gz regs-test
  $ tar -czf features-test.tar.gz Features.json
  $ hash() { (if command -v shasum >/dev/null; then shasum -a 256 "$1"; else sha256sum "$1"; fi) | cut -d' ' -f1; }
  $ cat > "$dir/download.manifest" <<EOF
  > ARCHITECTURE_RELEASE=test
  > BASE_URL=file://$PWD
  > ISA_A64_PREFIX=isa
  > ISA_A64_DIR=.
  > ISA_A64_SHA256=$(hash isa-test.tar.gz)
  > SYSREGS_PREFIX=regs
  > SYSREGS_DIR=.
  > SYSREGS_SHA256=$(hash regs-test.tar.gz)
  > FEATURES_PREFIX=features
  > FEATURES_DIR=.
  > FEATURES_SHA256=$(hash features-test.tar.gz)
  > EOF
  $ cp libdir/asl-pseudocode/generation.manifest libdir/asl-pseudocode/generate-pseudocode.sh "$dir/"
  $ cat > "$dir/bundler.py" <<'EOF'
  > import sys
  > from pathlib import Path
  > output = Path(sys.argv[sys.argv.index('-o') + 1])
  > if '--make-opns' in sys.argv:
  >     output = output / 'aarch64' / 'test.opn'
  >     output.parent.mkdir()
  > output.write_text('generated')
  > EOF
  $ cp "$dir/bundler.py" "$dir/build_features.py"
  $ cat > bin/curl <<'EOF'
  > #!/bin/sh
  > for arg; do output=$arg; done
  > echo "$output" >> "$mirror/downloads"
  > cp "$mirror/$output" "$output"
  > if [ -f "$mirror/interrupt" ]; then kill -INT "$PPID"; fi
  > EOF
  $ chmod +x bin/curl
  $ export mirror="$PWD" PATH="$PWD/bin:$PATH"
  $ generate() { herd7-install-asl-pseudocode -set-libdir 'test library' "$@" >log 2>&1; }

Report each missing dependency before downloading any archives.

  $ for file in download.manifest generate-pseudocode.sh generation.manifest bundler.py build_features.py; do
  >   mv "$dir/$file" saved
  >   if generate; then echo "Unexpected success without $file"; fi
  >   grep -Fq "$file" log || echo "Missing diagnostic for $file"
  >   mv saved "$dir/$file"
  > done
  $ test ! -e downloads

Download all three archives on first installation.

  $ generate || cat log
  $ cat downloads
  isa-test.tar.gz
  regs-test.tar.gz
  features-test.tar.gz

Reinstall without downloading and replace obsolete generated files.

  $ : > downloads
  $ mkdir "$dir/aarch64/old"
  $ touch "$dir/aarch64/old/obsolete.opn"
  $ chmod u-w "$dir/aarch64/old" "$dir/aarch64"
  $ generate || cat log
  $ cat downloads
  $ ls "$dir/aarch64"
  test.opn

Only replace the damaged archive.

  $ echo corrupt > "$dir/regs-test.tar.gz"
  $ generate || cat log
  $ cat downloads
  regs-test.tar.gz

A failed override preserves the cached archive and the previous installation.
The next invocation uses the original checksum.

  $ : > downloads
  $ echo previous > "$dir/features.asl"
  $ generate -features-sha256 "$(hash isa-test.tar.gz)"
  [1]
  $ cat downloads
  features-test.tar.gz
  $ grep 'SHA-256 mismatch' log
  herd7-install-asl-pseudocode: SHA-256 mismatch for features-test.tar.gz.
  $ cat "$dir/features.asl"
  previous
  $ cmp features-test.tar.gz "$dir/features-test.tar.gz"
  $ : > downloads
  $ generate || cat log
  $ cat downloads
  $ find "$dir" -name '.install-*'

Interrupt a download and retry without manual cleanup.

  $ mv "$dir/isa-test.tar.gz" saved.tar.gz
  $ touch interrupt
  $ echo previous > "$dir/shared_pseudocode.asl"
  $ generate
  [1]
  $ grep Interrupted log
  herd7-install-asl-pseudocode: Interrupted.
  $ cat "$dir/shared_pseudocode.asl"
  previous
  $ find "$dir" -name '.install-*' -o -name isa-test.tar.gz
  $ mv interrupt finished
  $ generate || cat log
  $ cmp saved.tar.gz "$dir/isa-test.tar.gz"

Fail on the last replacement and check that earlier replacements were undone.

  $ echo previous > "$dir/aarch64/test.opn"
  $ echo previous > "$dir/shared_pseudocode.asl"
  $ mv "$dir/registers-notice.html" saved.html
  $ mkdir "$dir/registers-notice.html"
  $ generate
  [1]
  $ grep -o 'Expected a file' log
  Expected a file
  $ cat "$dir/aarch64/test.opn" "$dir/shared_pseudocode.asl"
  previous
  previous
  $ find "$dir" -name '.install-*'
