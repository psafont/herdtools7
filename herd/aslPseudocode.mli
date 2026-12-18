(* SPDX-License-Identifier: CECILL-B *)

(** Find a generated ASL pseudocode file and give installation instructions
    if it is missing. *)
val find : libfind:(string -> string) -> string -> string
