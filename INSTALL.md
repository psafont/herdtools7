Binary installation with OPAM
=======================

[Install OPAM](https://opam.ocaml.org/doc/Install.html), then:

    % opam install herdtools7

Then, to get the newest version:

    % opam update
    % opam upgrade

If herd7 reports missing or incomplete Arm ASL pseudocode, run the command
it prints. For the default library directory, use

    % herd7-install-asl-pseudocode

If you use `herd7 -set-libdir DIR`, select the same library directory with

    % herd7-install-asl-pseudocode -set-libdir DIR

The installer needs Python 3.9 or later, `curl`, `tar`, and either `shasum` or
`sha256sum`. It downloads the archives directly from Arm, verifies their
SHA-256 checksums and generates the files in the `asl-pseudocode` subdirectory
of the selected library. This subdirectory must be writable and contain the
manifests and Python scripts shipped with herd7.

Opam does not manage the generated files. Rerun the installer after upgrading
herdtools7 or if generation was interrupted.

To select a different Arm release or override the archive checksums, see
[Choosing an Arm release](herd/libdir/asl-pseudocode/README.md#choosing-an-arm-release).

Source build
============

Requirements
------------

- OCaml (version >= 4.14.0)
- dune (version >= 3.14.0)
- menhir (version >= 20231231)
- zarith
- logs
- Python (version >= 3.9)

We strongly recommend to have this base software installed through the opam
package manager. This means an opam switch needs to be prepared before
installing the dependencies of the project. For example:

    % opam switch create herdtools7 --empty
    % eval $(opam config env --switch=herdtool7 --set-switch)
    % opam install . --deps-only

Notice: Compilation with ocamlbuild is not longer possible

Build
-----

    % make all

Testing
-------

The optional dependency `qcheck` can be installed with `opam` as follows:

    % opam install qcheck

Whether or not optional dependencies are installed, the following command
runs the tests, skipping the ones that necessitate non-available dependencies.

    % make test

More information on running more kinds of tests can be found at
[README-tests.md](README-tests.md)

Install
-------

Tools will be installed in PREFIX/bin, and various files in PREFIX/share/herdtools7.
By default (see Makefile) PREFIX is $HOME.
You can change PREFIX by editing the Makefile, or by explicitly defining it
when calling `make`, like so:

    % make PREFIX="$HOME/.local/" install
