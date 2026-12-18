(****************************************************************************)
(*                           the diy toolsuite                              *)
(*                                                                          *)
(* Jade Alglave, University College London, UK.                             *)
(* Luc Maranget, INRIA Paris-Rocquencourt, France.                          *)
(*                                                                          *)
(* Copyright 2010-present Institut National de Recherche en Informatique et *)
(* en Automatique, ARM Ltd and the authors. All rights reserved.            *)
(*                                                                          *)
(* This software is governed by the CeCILL-B license under French law and   *)
(* abiding by the rules of distribution of free software. You can use,      *)
(* modify and/ or redistribute the software under the terms of the CeCILL-B *)
(* license as circulated by CEA, CNRS and INRIA at the following URL        *)
(* "http://www.cecill.info". We also give a copy in LICENSE.txt.            *)
(****************************************************************************)

(** Utilities for running commands. *)

(** If a callback or signal handler raises [Sys.Break] during communication
    or while waiting, both {!run} and {!run-status} terminate and reap the
    child before propagating the exception. *)

type error

(** [string_of_error e] returns a human-readable representation of an error
 *  [e]. *)
val string_of_error : error -> string

(** [command bin args] returns a fully escaped command line for running the
 *  binary [bin] with arguments [args]. *)
val command : string -> string list -> string

val run :
  ?stdin:(out_channel -> unit) ->
  ?stdout:(in_channel -> unit) ->
  ?stderr:(in_channel -> unit) -> string -> string list -> (unit, error) result
(** [run ~stdin ~stdout ~stderr bin args] runs the binary [bin] with arguments
    [args]. The optional parameters [~stdin], [~stdout], and [~stderr] are
    functions that are applied to the stdin, stdout, and stderr of the command,
    in that order.
    It returns [Error] if the command does not exit successfully. *)

val run_status :
  ?stdin:(out_channel -> unit) ->
  ?stdout:(in_channel -> unit) ->
  ?stderr:(in_channel -> unit) -> string -> string list -> (int, error) result
(** [run_status ~stdin ~stdout ~stderr bin args] runs the binary [bin] with
    arguments [args], using the same I/O callbacks as {!run}. It returns
    [Ok code] if the child exits normally, even if [code] is nonzero, and
    [Error _] for any other process status. *)

module NonBlock : sig

(** Non blocking execution of command:
 * input (stdin) and outputs (stdout and stderr) are seen as non-blocking
 * line-oriented channels. This assumes that the underlying stdlib
 * functions behave properly as regards their internal structures
 * when would-block conditions are met. *)

val run :
  ?stdin:(unit -> string option) ->
  ?stdout:(string -> unit) ->
  ?stderr:(string -> unit) -> string -> string list -> (unit, error) result
(** [run ~stdin ~stdout ~stderr bin args] runs the binary [bin] with arguments
    [args]. The optional parameters [~stdin], [~stdout], and [~stderr] are
    functions that are applied to the stdin, stdout, and stderr of the command,
    in that order.
    It returns [Error] if the command does not exit successfully. *)

val run_status :
  ?stdin:(unit -> string option) ->
  ?stdout:(string -> unit) ->
  ?stderr:(string -> unit) -> string -> string list -> (int, error) result
(** [run_status ~stdin ~stdout ~stderr bin args] runs the binary [bin] with
    arguments [args], using the same I/O callbacks as {!run}. It returns
    [Ok code] if the child exits normally, even if [code] is nonzero, and
    [Error _] for any other process status. *)
end
