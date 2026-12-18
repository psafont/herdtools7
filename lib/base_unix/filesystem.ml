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

(** Filesystem and file utilities. *)

let read_file path f =
  let chan = open_in path in
  let ret = try
    f chan
  with e -> begin
    close_in chan ;
    raise e
  end in
  close_in chan ; ret

let write_file path f =
  let chan = open_out path in
  let ret = try
    f chan
  with e -> begin
    close_out chan ;
    raise e
  end in
  close_out chan ; ret

let rec remove_recursive path =
  let remove_item name = remove_recursive (Filename.concat path name) in
  match (Unix.lstat path).Unix.st_kind with
  | exception Unix.Unix_error (Unix.ENOENT, _, _) -> ()
  | Unix.S_DIR ->
      Array.iter remove_item (Sys.readdir path) ;
      Unix.rmdir path
  | _ -> Unix.unlink path

(* Seed the PRNG when loading the module. *)
let () = Random.self_init ()

let temp_name root =
  let name = Random.bits64 () in
  Printf.sprintf "%s/%Ld" root name

let new_temp_dir () =
  let rec try_name counter =
    let name = temp_name (Filename.get_temp_dir_name ()) in
    try Sys.mkdir name 0o700 ; name
    with Sys_error _ as e ->
      if counter >= 10 then raise e else try_name (counter + 1)
  in try_name 0
