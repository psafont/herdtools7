# SPDX-License-Identifier: BSD-3-Clause

# The remaining arguments after the paths form the generator command.

generate_instructions() (
  isa=$1 output=$2 log=$3
  shift 3
  cp "$isa/xhtml/notice.html" "$output/aarch64-notice.html"
  "$@" --make-opns -o "$output" --log-file "$log" "$isa"
)

generate_shared_pseudocode() (
  isa=$1 output=$2 log=$3
  shift 3
  cp "$isa/xhtml/notice.html" "$output/notice.html"
  touch "$output/shared_pseudocode.asl"
  "$@" --make-shared-pseudocode -o "$output/shared_pseudocode.asl" \
    --log-file "$log" "$isa/shared_pseudocode.xml"
)

generate_system_registers() (
  sysregs=$1 output=$2 log=$3
  shift 3
  cp "$sysregs/xhtml/notice.html" "$output/registers-notice.html"
  touch "$output/system_registers.asl"
  . ./generation.manifest
  set -- "$@" --make-regs -o "$output/system_registers.asl" --log-file "$log"
  IFS=,
  for reg in $SYSTEM_REGISTERS; do
    set -- "$@" "$sysregs/$reg.xml"
  done
  "$@"
)

generate_features() (
  . "$pseudocode_dir/generation.manifest"
  "${PYTHON:-python3}" "$pseudocode_dir/build_features.py" -o "$2/features.asl" \
    --extra-features "$EXTRA_FEATURES" "$1"
)
