Exercise both lookups using a library with no generated ASL pseudocode.

  $ mkdir -p clean-lib/asl-pseudocode
  $ cp libdir/*.cat clean-lib/
  $ cp libdir/asl-pseudocode/patches*.asl libdir/asl-pseudocode/physmem*.asl libdir/asl-pseudocode/implementations.asl clean-lib/asl-pseudocode/
  $ cp ../instructions/AArch64.ASL/ADD01.litmus ../instructions/ASL/assign1.litmus .
  $ unset HERDLIB

  $ herd7 -set-libdir clean-lib -variant asl ADD01.litmus
  Warning: File "ADD01.litmus": Cannot find file asl-pseudocode/aarch64/dpimm/addsub_imm/ADD_32_addsub_imm.opn
  ASL pseudocode is missing or incomplete. Install it with:
    herd7-install-asl-pseudocode -set-libdir 'clean-lib'
  [2]
  $ herd7 -set-libdir clean-lib -variant asl+aarch64 assign1.litmus
  Warning: File "assign1.litmus": Cannot find file asl-pseudocode/shared_pseudocode.asl
  ASL pseudocode is missing or incomplete. Install it with:
    herd7-install-asl-pseudocode -set-libdir 'clean-lib'
  [2]

Both tests also run without the variants that request the Arm pseudocode.

  $ herd7 -set-libdir clean-lib ADD01.litmus > add.out
  $ grep '^Test ADD01 ' add.out
  Test ADD01 Required
  $ herd7 -set-libdir clean-lib assign1.litmus > assign.out
  $ grep '^Test assign1 ' assign.out
  Test assign1 Required
