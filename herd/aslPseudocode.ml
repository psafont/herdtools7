(* SPDX-License-Identifier: CECILL-B *)

let find ~libfind name =
  let path = Filename.concat "asl-pseudocode" name in
  try libfind path with
  | Base.Misc.Fatal msg ->
      let libdir = !Opts.libdir in
      let args =
        if libdir = Opts.default_libdir then ""
        else " -set-libdir " ^ Filename.quote libdir in
      Warn.fatal
        "%s\nASL pseudocode is missing or incomplete. Install it with:\n  \
         herd7-install-asl-pseudocode%s"
        msg args
