(* SPDX-License-Identifier: CECILL-B *)

open Base_unix

let ( / ) = Filename.concat

let fail fmt = Printf.ksprintf failwith fmt

let curl = "curl"
let tar = "tar"

let python = "python3"
let python_major, python_minor = 3, 9
let python_requirement =
  Printf.sprintf "%s (%d.%d or later)" python python_major python_minor

let checksum_commands = ["shasum", ["-a"; "256"]; "sha256sum", []]
let checksum_requirement = String.concat " or " (List.map fst checksum_commands)

type dependencies = {
  curl : url:string -> output:string -> unit;
  tar : archive:string -> member:string -> unit;
  checksum : string -> string;
  python : string;
  generate : string list -> unit;
  bundler : string;
  build_features : string;
  download_manifest : string;
  generation_manifest : string;
}

let dependencies dir =
  let run ?stdout program args =
    match Command.run ?stdout program args with
    | Ok () -> ()
    | Error e -> failwith (Command.string_of_error e) in
  let capture program args =
    let contents = ref "" in
    run ~stdout:(fun ic -> contents := In_channel.input_all ic) program args;
    !contents in
  let shell = "/bin/sh" in
  let find command =
    match capture shell ["-c"; "command -v \"$1\" || :"; "sh"; command] |> String.trim with
    | "" -> None
    | path when Filename.is_relative path -> Some (Sys.getcwd () / path)
    | path -> Some path in
  let require ?description command =
    match find command with
    | Some path -> path
    | None -> fail "%s is required." (Option.value description ~default:command) in
  let curl = require curl in
  let tar = require tar in
  let python = require ~description:python_requirement python in
  let file name =
    let path = dir / name in
    Unix.access path [Unix.R_OK];
    path in
  let download_manifest = file "download.manifest" in
  let generator = file "generate-pseudocode.sh" in
  let generation_manifest = file "generation.manifest" in
  let bundler = file "bundler.py" in
  let build_features = file "build_features.py" in
  let checksum =
    let resolve (name, args) =
      Option.map (fun cmd path -> capture cmd (args @ [path])) (find name) in
    match List.find_map resolve checksum_commands with
    | None -> fail "%s is required." checksum_requirement
    | Some checksum -> checksum in
  let deps = {
    curl = (fun ~url ~output ->
      run curl ["--fail"; "--location"; "--retry"; "3"; url; "--output"; output]);
    tar = (fun ~archive ~member -> run tar ["-zxf"; archive; member]);
    checksum; python;
    generate = (fun args -> run shell (generator :: args));
    bundler; build_features; download_manifest; generation_manifest;
  } in
  let check = Printf.sprintf "import sys; sys.exit(sys.version_info < (%d, %d))"
      python_major python_minor in
  if Result.is_error (Command.run deps.python ["-c"; check]) then
    fail "%s is required." python_requirement;
  deps

let manifest path =
  let parse fields line =
    let line = String.trim line in
    if line = "" || line.[0] = '#' then fields
    else match String.index_opt line '=' with
    | Some i ->
        let key = String.sub line 0 i in
        let value = String.sub line (i + 1) (String.length line - i - 1) in
        (key, value) :: fields
    | None -> fail "Invalid entry in %s: %s" path line in
  let fields = In_channel.with_open_text path (Base.Channel.fold_lines parse []) in
  let fields = List.rev fields in
  fun key ->
    match List.assoc_opt key fields with
    | Some value -> value
    | None -> fail "Missing %s in %s." key path

let fetch_and_extract deps cache manifest release overrides kind member =
  let name = manifest (kind ^ "_PREFIX") ^ "-" ^ release in
  let expected = match List.assoc_opt kind overrides with
    | Some checksum -> checksum
    | None -> manifest (kind ^ "_SHA256") in
  let archive = name ^ ".tar.gz" in
  let cached = cache / archive in
  let matches path = String.starts_with ~prefix:(expected ^ " ") (deps.checksum path) in
  if not (Sys.file_exists cached && matches cached) then begin
    let url = String.concat "/" [manifest "BASE_URL"; manifest (kind ^ "_DIR"); archive] in
    Printf.printf "Downloading %s from Arm...\n%!" archive;
    deps.curl ~url ~output:archive;
    if not (matches archive) then fail "SHA-256 mismatch for %s." archive;
    Unix.rename archive cached
  end;
  let path = member name in
  deps.tar ~archive:cached ~member:path;
  path

let notice = "notice.html"
let instructions_notice = "aarch64-notice.html"
let registers_notice = "registers-notice.html"
let shared = "shared_pseudocode.asl"
let registers = "system_registers.asl"
let features = "features.asl"
let instructions = "aarch64"
let output_files = [shared; registers; features; notice; instructions_notice; registers_notice]

let generate deps isa sysregs features_json =
  (* Keep input paths relative to the staging directory in generated ASL. *)
  List.iter (fun path -> Unix.symlink path (Filename.basename path))
    [deps.generation_manifest; deps.bundler; deps.build_features];
  deps.generate ["instructions"; isa; "."; "instructions.log"];
  deps.generate ["shared-pseudocode"; isa; "."; "shared.log"];
  deps.generate ["system-registers"; sysregs; "."; "registers.log"];
  deps.generate ["features"; features_json; "."]

let rec has_instructions path =
  match (Unix.lstat path).Unix.st_kind with
  | Unix.S_DIR ->
      Array.exists (fun name -> has_instructions (path / name)) (Sys.readdir path)
  | Unix.S_REG -> Filename.check_suffix path ".opn"
  | _ -> false

let validate output =
  List.iter (fun name ->
    match Unix.lstat (output / name) with
    | {Unix.st_kind = Unix.S_REG; st_size; _} when st_size > 0 -> ()
    | _ -> fail "Generation produced no %s." name) output_files;
  if not (has_instructions (output / instructions)) then
    failwith "Generation produced no AArch64 instruction pseudocode."

let signals = [Sys.sighup; Sys.sigint; Sys.sigterm]

let publish dir stage undo =
  let backup = stage / "previous" in
  Unix.mkdir backup 0o700;
  let move src dst =
    Unix.rename src dst;
    undo := (fun () -> Unix.rename dst src) :: !undo in
  let save name target =
    match Unix.lstat target with
    | exception Unix.Unix_error (Unix.ENOENT, _, _) -> ()
    | {Unix.st_kind = Unix.S_DIR; _} when name <> instructions ->
        fail "Expected a file at %s." target
    | stats ->
        (* Moving a directory to another parent can require write access. *)
        let mode = stats.Unix.st_perm in
        if stats.Unix.st_kind = Unix.S_DIR && mode land 0o200 = 0 then begin
          Unix.chmod target (mode lor 0o200);
          undo := (fun () -> Unix.chmod target mode) :: !undo
        end;
        move target (backup / name) in
  List.iter (fun name ->
    let target = dir / name in
    save name target;
    move (stage / name) target) (instructions :: output_files);
  if List.exists (fun s -> List.mem s signals) (Unix.sigpending ()) then
    raise Sys.Break

(* Old generated directories can be read-only. Never follow symlinks when
   making a discarded tree writable. *)
let rec make_writable path =
  let stats = Unix.lstat path in
  if stats.Unix.st_kind = Unix.S_DIR then begin
    if stats.Unix.st_perm land 0o700 <> 0o700 then
      Unix.chmod path (stats.Unix.st_perm lor 0o700);
    Array.iter (fun name -> make_writable (path / name)) (Sys.readdir path)
  end

let cleanup stage =
  try
    try Filesystem.remove_recursive stage with
    | Unix.Unix_error ((Unix.EACCES | Unix.EPERM), _, _) | Sys_error _ ->
        make_writable stage;
        Filesystem.remove_recursive stage
  with (Unix.Unix_error _ | Sys_error _) as e ->
    Printf.eprintf "Warning: could not clean up %s: %s\n%!" stage (Printexc.to_string e)

(* Stage on the destination filesystem for rename. Allow interrupts while
   running the tools, but defer them during replacement and cleanup. *)
let with_stage dir prepare =
  let original_dir = Sys.getcwd () in
  let stage = dir / Printf.sprintf ".install-%Ld" (Random.bits64 ()) in
  let mask = Unix.sigprocmask Unix.SIG_BLOCK signals in
  let restore () = ignore (Unix.sigprocmask Unix.SIG_SETMASK mask) in
  let leave_stage () =
    ignore (Unix.sigprocmask Unix.SIG_BLOCK signals);
    Sys.chdir original_dir in
  Unix.mkdir stage 0o700;
  let undo = ref [] in
  begin try
    Sys.chdir stage;
    restore ();
    prepare stage;
    leave_stage ();
    publish dir stage undo
  with e ->
    leave_stage ();
    (* Keep the backup if rollback itself fails. *)
    List.iter (fun restore -> restore ()) !undo;
    cleanup stage;
    raise e
  end;
  cleanup stage;
  try restore () with Sys.Break -> failwith "Interrupted after ASL pseudocode was installed."

let install deps dir overrides =
  let manifest = manifest deps.download_manifest in
  let release = manifest "ARCHITECTURE_RELEASE" in
  let fetch = fetch_and_extract deps dir manifest release overrides in
  Printf.printf "Installing ASL pseudocode for Arm release %s in %s\n%!" release dir;
  with_stage dir (fun stage ->
    let isa = fetch "ISA_A64" Fun.id in
    let sysregs = fetch "SYSREGS" Fun.id in
    let features = fetch "FEATURES" (fun _ -> "Features.json") in
    Printf.printf "Generating ASL pseudocode...\n%!";
    generate deps isa sysregs features;
    validate stage);
  print_endline "ASL pseudocode installed successfully."

let () =
  let command_name = Filename.basename Sys.argv.(0) in
  let requirements = [curl; tar; python_requirement; checksum_requirement] in
  let usage =
    Printf.sprintf "Usage: %s [options]\n\
     Download, verify and generate the Arm ASL pseudocode for herd7.\n\
     Verified archives are cached in DIR/asl-pseudocode.\n\
     Requires %s.\n"
      command_name (String.concat ", " requirements) in
  let checksums = ref [] in
  let checksum kind = Arg.String (fun value ->
    let value = String.lowercase_ascii value in
    let is_hex = function '0' .. '9' | 'a' .. 'f' -> true | _ -> false in
    if String.length value <> 64 || not (String.for_all is_hex value) then
      raise (Arg.Bad "Expected a SHA-256 checksum of 64 hexadecimal digits");
    checksums := (kind, value) :: !checksums) in
  let options = [
    "-set-libdir", Arg.Set_string Herd_core.Opts.libdir,
      "DIR Set the herd library directory";
    "-isa-a64-sha256", checksum "ISA_A64",
      "HASH Override the SHA-256 checksum for the A64 instruction archive";
    "-sysregs-sha256", checksum "SYSREGS",
      "HASH Override the SHA-256 checksum for the system register archive";
    "-features-sha256", checksum "FEATURES",
      "HASH Override the SHA-256 checksum for the features archive";
  ] in
  let unexpected arg = raise (Arg.Bad ("Unexpected argument " ^ arg)) in
  let report message =
    Printf.eprintf "%s: %s\n" command_name message;
    exit 1 in
  try
    List.iter
      (fun signal -> Sys.set_signal signal (Sys.Signal_handle (fun _ -> raise Sys.Break)))
      signals;
    Arg.parse options unexpected usage;
    let libdir = !Herd_core.Opts.libdir in
    if libdir = "" then failwith "The library directory is empty.";
    let dir = Unix.realpath (libdir / "asl-pseudocode") in
    let deps = dependencies dir in
    install deps dir !checksums
  with
  | Sys.Break -> report "Interrupted."
  | Failure message | Sys_error message -> report message
  | Unix.Unix_error (err, operation, path) ->
      report (Printf.sprintf "%s %s: %s" operation path (Unix.error_message err))
