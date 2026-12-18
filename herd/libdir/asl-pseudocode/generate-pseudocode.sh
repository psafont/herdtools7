#!/bin/sh
# SPDX-License-Identifier: BSD-3-Clause

# Run this script from the directory containing generation.manifest.
#
# sh generate-pseudocode.sh instructions ISA_DIR OUT_DIR LOG_FILE [COMMAND ...]
#     Extract instruction pseudocode into .opn files under aarch64/
#     and copy the ISA notice to aarch64-notice.html.
# sh generate-pseudocode.sh shared-pseudocode ISA_DIR OUT_DIR LOG_FILE [COMMAND ...]
#     Extract shared_pseudocode.xml into shared_pseudocode.asl
#     and copy the ISA notice to notice.html.
# sh generate-pseudocode.sh system-registers SYSREGS_DIR OUT_DIR LOG_FILE [COMMAND ...]
#     Generate system_registers.asl for the registers listed in
#     generation.manifest and copy the register notice to registers-notice.html.
# sh generate-pseudocode.sh features FEATURES_JSON OUT_DIR [COMMAND ...]
#     Generate features.asl from the release's feature list and the
#     extra features listed in generation.manifest.
#
# ISA_DIR and SYSREGS_DIR must contain the unpacked XML files. FEATURES_JSON is
# the path to Features.json. OUT_DIR must exist. COMMAND defaults to
# python3 build_features.py for features and python3 bundler.py -vv otherwise.

set -eu

usage() {
  echo "Usage: $0 {instructions|shared-pseudocode|system-registers} XML_DIR OUT_DIR LOG_FILE [COMMAND ...]" >&2
  echo "       $0 features FEATURES_JSON OUT_DIR [COMMAND ...]" >&2
  exit 2
}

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
  for reg in $A64_REGS; do
    set -- "$@" "$sysregs/AArch64-$reg.xml"
  done
  for reg in $EXT_REGS; do
    set -- "$@" "$sysregs/ext-$reg.xml"
  done
  for reg in $A32_REGS; do
    set -- "$@" "$sysregs/AArch32-$reg.xml"
  done
  unset IFS
  "$@"
)

generate_features() (
  features=$1 output=$2
  shift 2
  . ./generation.manifest
  "$@" -o "$output/features.asl" --extra-features "$EXTRA_FEATURES" "$features"
)

[ "$#" -gt 0 ] || usage
subcommand=$1
shift
if [ "$subcommand" = features ]; then
  [ "$#" -ge 2 ] || usage
  [ "$#" -gt 2 ] || set -- "$@" python3 build_features.py
  generate_features "$@"
  exit
fi

[ "$#" -ge 3 ] || usage
[ "$#" -gt 3 ] || set -- "$@" python3 bundler.py -vv
case "$subcommand" in
  instructions)      generate_instructions "$@" ;;
  shared-pseudocode) generate_shared_pseudocode "$@" ;;
  system-registers)  generate_system_registers "$@" ;;
  *) usage ;;
esac
