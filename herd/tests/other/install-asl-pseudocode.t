Reject a bad download before extracting it and preserve the installed files.
The local curl stub returns invalid archive contents.

  $ mkdir -p bin tmp 'test library/asl-pseudocode'
  $ cp libdir/asl-pseudocode/*.manifest libdir/asl-pseudocode/*.py libdir/asl-pseudocode/*.sh 'test library/asl-pseudocode/'
  $ cat > bin/curl <<'EOF'
  > #!/bin/sh
  > for arg; do output=$arg; done
  > echo 'invalid archive' > "$output"
  > EOF
  $ chmod +x bin/curl
  $ echo 'previous installation' > 'test library/asl-pseudocode/shared_pseudocode.asl'
  $ TMPDIR="$PWD/tmp" PATH="$PWD/bin:$PATH" herd7-install-asl-pseudocode -set-libdir 'test library' > install.log 2>&1
  [1]
  $ grep -o '^herd7-install-asl-pseudocode: SHA-256 mismatch' install.log
  herd7-install-asl-pseudocode: SHA-256 mismatch
  $ ls -A tmp
  $ cat 'test library/asl-pseudocode/shared_pseudocode.asl'
  previous installation

The source-tree Make target accepts a Python interpreter with arguments.

  $ mkdir -p source/AARCHMRS_A_profile_FAT-test
  $ cp 'test library/asl-pseudocode/'* source/
  $ cp libdir/asl-pseudocode/Makefile source/
  $ echo '{"parameters":[{"name":"FEAT_TEST"}]}' > source/AARCHMRS_A_profile_FAT-test/Features.json
  $ (unset MAKEFLAGS MFLAGS; make -s -C source features ARCHITECTURE_RELEASE=test 'PYTHON=python3 -B') > make.log
  $ grep FEAT_TEST source/features.asl
    FEAT_TEST,
