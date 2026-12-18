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
  "${PYTHON:-python3}" "$pseudocode_dir/bundler.py" "$@" \
    --make-regs -o "$output/system_registers.asl" --log-file "$log" \
    "$sysregs/AArch64-sctlr_el2.xml" "$sysregs/AArch64-sctlr_el1.xml" \
    "$sysregs/AArch64-sctlr2_el2.xml" "$sysregs/AArch64-tcr_el1.xml" \
    "$sysregs/AArch64-tcr_el2.xml" "$sysregs/AArch64-oslsr_el1.xml" \
    "$sysregs/AArch64-hcr_el2.xml" "$sysregs/AArch64-ttbr1_el1.xml" \
    "$sysregs/AArch64-ttbr0_el1.xml" "$sysregs/AArch64-spsr_el1.xml" \
    "$sysregs/AArch64-spsr_el2.xml" "$sysregs/AArch64-mair_el1.xml" \
    "$sysregs/AArch64-s2pir_el2.xml" "$sysregs/AArch64-hpfar_el2.xml" \
    "$sysregs/ext-edscr.xml" "$sysregs/AArch32-scr.xml"
)

generate_features() (
  "${PYTHON:-python3}" "$pseudocode_dir/build_features.py" -o "$2/features.asl" \
    --extra-features FEAT_RASSA_ACR,FEAT_RASSAv2 "$1"
)
