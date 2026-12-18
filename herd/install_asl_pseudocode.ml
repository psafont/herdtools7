(* SPDX-License-Identifier: CECILL-B *)

open Base_unix

let ( / ) = Filename.concat
let ( let* ) = Result.bind
let ( let+ ) result f = Result.map f result

type tool = Curl | Tar | Python | Checksum

let dependencies =
  [ Curl, ["curl", []];
    Tar, ["tar", []];
    Python, ["python3", []];
    Checksum, ["shasum", ["-a"; "256"]; "sha256sum", []] ]

let command_names candidates = String.concat " or " (List.map fst candidates)

type error = Message of string | Interrupted

let error fmt = Printf.ksprintf (fun message -> Error (Message message)) fmt

let error_message = function
  | Message message -> message
  | Interrupted -> "Interrupted."

let protect f =
  try f () with
  | Sys.Break -> Error Interrupted
  | Sys_error message -> error "%s" message
  | Unix.Unix_error (err, operation, path) ->
      error "%s %s: %s" operation path (Unix.error_message err)

let io f = protect (fun () -> Ok (f ()))

let rec iter f = function
  | [] -> Ok ()
  | item :: rest ->
      let* () = f item in
      iter f rest

let run_process ?stdout program args =
  protect (fun () ->
    Command.run ?stdout program args
    |> Result.map_error (fun e -> Message (Command.string_of_error e)))

let capture_process program args =
  let contents = ref "" in
  let stdout input = contents := In_channel.input_all input in
  let+ () = run_process ~stdout program args in
  !contents

let executable name =
  let+ output = capture_process "/bin/sh" ["-c"; "command -v \"$1\" || :"; "sh"; name] in
  output <> ""

let select_command candidates =
  let rec select = function
    | [] -> error "%s is required." (command_names candidates)
    | ((name, _) as command) :: rest ->
        let* available = executable name in
        if available then Ok command else select rest in
  select candidates

let resolve_commands () =
  List.fold_left
    (fun resolved (tool, candidates) ->
      let* resolved = resolved in
      let+ command = select_command candidates in
      (tool, command) :: resolved)
    (Ok []) dependencies

let cached_commands = ref None

let commands () =
  match !cached_commands with
  | Some result -> result
  | None ->
      let result = resolve_commands () in
      cached_commands := Some result;
      result

let invoke runner tool args =
  let* commands = commands () in
  match List.assoc_opt tool commands with
  | Some (name, options) -> runner name (options @ args)
  | None -> error "Dependency configuration is incomplete."

let run = invoke (run_process ?stdout:None)
let capture = invoke capture_process

let check_dependencies () =
  let* _ = commands () in
  match run Python ["-c"; "import sys; sys.exit(sys.version_info < (3, 9))"] with
  | Error (Message _) -> error "Python 3.9 or later is required."
  | result -> result

let manifest path =
  let parse fields line =
    let* fields = fields in
    let line = String.trim line in
    if line = "" || line.[0] = '#' then Ok fields
    else match String.index_opt line '=' with
    | Some i ->
        let key = String.sub line 0 i in
        let value = String.sub line (i + 1) (String.length line - i - 1) in
        Ok ((key, value) :: fields)
    | None -> error "Invalid entry in %s: %s" path line in
  let+ fields = protect (fun () ->
    In_channel.with_open_text path (Base.Channel.fold_lines parse (Ok []))) in
  let fields = List.rev fields in
  fun key ->
    match List.assoc_opt key fields with
    | Some value -> Ok value
    | None -> error "Missing %s in %s." key path

let fetch_and_extract manifest release kind member =
  let* prefix = manifest (kind ^ "_PREFIX") in
  let* base_url = manifest "BASE_URL" in
  let* directory = manifest (kind ^ "_DIR") in
  let* expected = manifest (kind ^ "_SHA256") in
  let name = prefix ^ "-" ^ release in
  let archive = name ^ ".tar.gz" in
  let url = String.concat "/" [base_url; directory; archive] in
  Printf.printf "Downloading %s from Arm...\n%!" archive;
  let* () =
    run Curl ["--fail"; "--location"; "--retry"; "3"; url; "--output"; archive] in
  let* hash = capture Checksum [archive] in
  if not (String.starts_with ~prefix:(expected ^ " ") hash) then
    error "SHA-256 mismatch for %s." archive
  else
    let path = member name in
    let+ () = run Tar ["-zxf"; archive; path] in
    path

let notice = "notice.html"
let instructions_notice = "aarch64-notice.html"
let registers_notice = "registers-notice.html"
let shared = "shared_pseudocode.asl"
let registers = "system_registers.asl"
let features = "features.asl"
let instructions = "aarch64"
let output_files = [shared; registers; features; notice; instructions_notice; registers_notice]

let remove_generated dir =
  let unlink name =
    try Unix.unlink (dir / name) with Unix.Unix_error (Unix.ENOENT, _, _) -> () in
  io (fun () ->
    List.iter unlink output_files;
    Filesystem.remove_recursive (dir / instructions))

let generate output isa sysregs features_json =
  let* config = manifest (output / "generation.manifest") in
  let* system_registers = config "SYSTEM_REGISTERS" in
  let* extra_features = config "EXTRA_FEATURES" in
  let* () = remove_generated output in
  let copy_notice source name = io (fun () ->
    let contents = In_channel.with_open_bin (source / "xhtml" / notice) In_channel.input_all in
    Out_channel.with_open_bin (output / name) (fun chan -> output_string chan contents)) in
  let bundle mode destination log inputs =
    run Python
      ([output / "bundler.py"; "-vv"; mode; "-o"; destination; "--log-file"; log] @ inputs) in
  let* () = copy_notice isa instructions_notice in
  let* () = bundle "--make-opns" output "instructions.log" [isa] in
  let* () = copy_notice isa notice in
  let* () = bundle "--make-shared-pseudocode" (output / shared) "shared.log" [isa / "shared_pseudocode.xml"] in
  let* () = copy_notice sysregs registers_notice in
  let xml = String.split_on_char ',' system_registers
            |> List.map (fun reg -> sysregs / (reg ^ ".xml")) in
  let* () = bundle "--make-regs" (output / registers) "registers.log" xml in
  run Python [output / "build_features.py"; "-o"; output / features;
              "--extra-features"; extra_features; features_json]

let stat path =
  io (fun () ->
    try Some (Unix.lstat path) with Unix.Unix_error (Unix.ENOENT, _, _) -> None)

let rec has_instructions path =
  let* stats = stat path in
  match stats with
  | Some {Unix.st_kind = Unix.S_DIR; _} ->
      let* names = io (fun () -> Sys.readdir path) in
      let rec scan index =
        if index = Array.length names then Ok false
        else
          let* found = has_instructions (path / names.(index)) in
          if found then Ok true else scan (index + 1) in
      scan 0
  | Some {Unix.st_kind = Unix.S_REG; _} -> Ok (Filename.check_suffix path ".opn")
  | _ -> Ok false

let validate output =
  let* () = iter
    (fun name ->
      let* stats = stat (output / name) in
      match stats with
      | Some {Unix.st_kind = Unix.S_REG; st_size; _} when st_size > 0 -> Ok ()
      | _ -> error "Generation produced no %s." name)
    output_files in
  let* found = has_instructions (output / instructions) in
  if found then Ok ()
  else error "Generation produced no AArch64 instruction pseudocode."

let install () =
  let libdir = !Herd_core.Opts.libdir in
  let* pseudocode_dir =
    if libdir = "" then error "The library directory is empty."
    else io (fun () -> Unix.realpath (libdir / "asl-pseudocode")) in
  let* original_dir = io Sys.getcwd in
  let* () = check_dependencies () in
  let* manifest = manifest (pseudocode_dir / "download.manifest") in
  let* release = manifest "ARCHITECTURE_RELEASE" in
  let* tmp = io Filesystem.new_temp_dir in
  let result =
    protect (fun () ->
      Sys.chdir tmp;
      Printf.printf "Installing ASL pseudocode for Arm release %s in %s\n%!" release pseudocode_dir;
      let fetch = fetch_and_extract manifest release in
      let* isa = fetch "ISA_A64" Fun.id in
      let* sysregs = fetch "SYSREGS" Fun.id in
      let* features = fetch "FEATURES" (fun name -> name / "Features.json") in
      Printf.printf "Generating ASL pseudocode...\n%!";
      let* () = generate pseudocode_dir isa sysregs features in
      validate pseudocode_dir) in
  let cleanup = io (fun () ->
    Sys.chdir original_dir;
    Filesystem.remove_recursive tmp) in
  match result, cleanup with
  | Ok (), Ok () -> io (fun () -> print_endline "ASL pseudocode installed successfully.")
  | Error original, Ok () -> Error original
  | Ok (), Error cleanup -> Error cleanup
  | Error original, Error cleanup ->
      error "%s\nCleanup failed: %s" (error_message original) (error_message cleanup)

let command_name = Filename.basename Sys.argv.(0)

let () =
  let requirements = List.map (fun (_, candidates) -> command_names candidates) dependencies in
  let usage =
    Printf.sprintf "Usage: %s [-set-libdir DIR]\n\
     Download, verify and generate the Arm ASL pseudocode for herd7.\n\
     Requires %s. Python must be 3.9 or later."
      command_name (String.concat ", " requirements) in
  let options = ["-set-libdir", Arg.Set_string Herd_core.Opts.libdir,
                 "DIR Set the herd library directory"] in
  let unexpected arg = raise (Arg.Bad ("Unexpected argument " ^ arg)) in
  Arg.parse options unexpected usage;
  let result = protect (fun () ->
    List.iter
      (fun signal -> Sys.set_signal signal (Sys.Signal_handle (fun _ -> raise Sys.Break)))
      [Sys.sighup; Sys.sigint; Sys.sigterm];
    install ()) in
  match result with
  | Ok () -> ()
  | Error failure ->
      Printf.eprintf "%s: %s\n" command_name (error_message failure);
      exit 1
