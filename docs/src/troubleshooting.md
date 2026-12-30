# Troubleshooting

This page lists the problems you can meet when running `gen.sh`, with the message you see and the fix.
Each message was produced by a real run against the ROCm 10.3 headers in `/opt/rocm/include`, and long ones are trimmed with `...`.
For the meaning of each metadata value, see [The metadata file](@ref).

## The run stops on a metadata entry that does not apply

With `ROCM_FORTRAN_STRICT=1`, the run stops when an entry does not fit the parsed C argument.

```text
ERROR: LoadError: ROCM_FORTRAN_STRICT: rocsparse.toml: 8 value(s) that do not apply to the C argument (a header that changed, or a variant that inherits a table): their entries are ignored, so these arguments bind as their C declaration says; fix or remove them: rocsparse_scsritilu0_history data = "nullable" (not a pointer to one value or struct), rocsparse_scsritilu0_history buffer_size = "scalar-host" (not a pointer to a value), ...
```

Without `ROCM_FORTRAN_STRICT`, the same message is a warning, the entry is ignored and the run goes on.

1. Read the reason in parentheses after each entry.
   `not a pointer to a value` means a `scalar-*` value on an argument passed by value.
   `not a pointer to one value or struct` means `nullable` on a data buffer.
   `not a data buffer` means a rank, `buffer`, `devptr` or `always-c-ptr` on an argument that is already `type(c_ptr)`.
2. Run `./gen.sh --explain <c-function>` to see the table and the C header it read.
3. Fix the value, or remove the entry if the header changed and it is no longer needed.
   For a data buffer that may be NULL, use `always-c-ptr`, since `nullable` does not apply to a buffer.
4. When the table belongs to a base function and only a `_64` or `_spt` variant fails, give the variant its own table (see [Variants](@ref)).

The run also stops when the metadata file itself is malformed, with or without `ROCM_FORTRAN_STRICT`.
[Errors when the file is loaded](@ref) lists those messages.

## A metadata entry has no effect

A table whose functions the headers do not declare, or an argument the function does not have, is never applied.
The run only warns, even with `ROCM_FORTRAN_STRICT=1`, so the problem is easy to miss in CI.

```text
┌ Warning: rocsparse.toml: 4 table(s) match no declared function (a typo, a removed API, or one newer than these headers):
│   stale_keys =
│    4-element Vector{String}:
│     "rocsparse_ccsritilu0_histroy (from [rocsparse_{s,d,c,z}csritilu0_histroy])"
│     ...
┌ Warning: rocsparse.toml: 4 argument name(s) the function does not have:
│   stale_args =
│    4-element Vector{String}:
│     "rocsparse_ccsritilu0_compute_" ⋯ 31 bytes ⋯ "ritilu0_compute_ex]) nmaxitr"
│     ...
```

1. Correct the spelling of the function or the argument.
   Argument names are the C names from the header, such as `nmaxiter`, not the module names such as `myInfo`.
2. If the function was removed from the headers, remove its table.
3. If the function is newer than the headers you generate from, keep the table and generate from newer headers.
4. Run `./gen.sh --explain <c-function>` and check that the entry appears.

A variant that has its own table also loses every key of its base table that it does not repeat.
The run warns about it (see [Variants](@ref)).

## A message is cut in the middle

Julia shortens long strings in a list, as in `"[rocsparse_csritilu0_buffer_s" ⋯ 18 bytes ⋯ "size query: a size_t output)"`.
The text is not lost.
Run `./gen.sh --explain` on the function to see the full finding.

```text
$ ./gen.sh --explain rocsparse_csritilu0_buffer_size
rocsparse_csritilu0_buffer_size: .../src/rocsparse/metadata/rocsparse.toml
  [rocsparse_csritilu0_buffer_size]
    buffer_size = "scalar-host"
  C signature (/opt/rocm/include/rocsparse/rocsparse.h):
    buffer_size: the table only repeats the default "scalar-host" (size query: a size_t output); remove it
```

## The headers are not found

`ROCM_INCLUDE` must name the `include` directory of a ROCm installation, the one that contains `hip/`.

```text
$ ROCM_INCLUDE=/opt/rocm/includ ./gen.sh rocsparse
==> generating into ...
[ Info: rocm-fortran-generator 1.0.0
generate_all.jl: no such header directory: /opt/rocm/includ
```

```text
$ ROCM_INCLUDE=/opt/rocm/include/rocsparse ./gen.sh rocsparse
...
generate_all.jl: no HIP headers (hip/) in /opt/rocm/include/rocsparse: not a ROCm include dir
```

1. Check the path with `ls $ROCM_INCLUDE/hip`.
2. Set `ROCM_INCLUDE` to that directory, or unset it to use `/opt/rocm/include`.

A checkout given in `ROCM_LIBRARIES` or `ROCM_SYSTEMS` must be the top of a rocm-libraries or rocm-systems clone.

```text
generate_all.jl: not a rocm-libraries/rocm-systems checkout (no projects/): ~/not-a-checkout
```

`ROCM_SYSTEMS` brings its own HIP headers, so `ROCM_INCLUDE` cannot be set with it.

```text
gen.sh: ROCM_INCLUDE cannot be combined with ROCM_SYSTEMS (HIP comes from the checkout)
```

Unset `ROCM_INCLUDE` for that run.
[Regenerating](@ref) explains which variables to set for each case.

## Clang reports errors in the headers

The generator parses the headers with Clang and stops on any Clang error.
This happens when a header includes a file that is not in the include path, for example from a partial installation.
In this run `rocsparse-version.h` was removed from a copy of the headers.

```text
~/include/rocsparse/rocsparse.h:36:10: fatal error: 'rocsparse-version.h' file not found
...
┌ Error: ~/include/rocsparse/rocsparse.h:36:10: fatal error: 'rocsparse-version.h' file not found
└ @ Main .../src/common/clang_args.jl:498
ERROR: LoadError: 1 Clang error(s) parsing the headers
...
┌ Error: Failed to generate rocsparse: exit code 1
```

1. Read the first Clang line. It names the header and the line that failed.
2. For a missing file, check that the library and its dependencies are fully installed under `ROCM_INCLUDE`, or present in the checkout.
3. For a missing type or macro, check that the headers of the library and of HIP come from the same ROCm release.

Clang warnings do not stop the run.
When a library fails, the other libraries are still generated, and the summary says which output is stale.

## `--overwrite` refuses to run

`--overwrite` copies each module into a checkout, so the run must read one.

```text
$ ./gen.sh --overwrite rocsparse
...
generate_all.jl: --overwrite needs ROCM_LIBRARIES or ROCM_SYSTEMS (a checkout to write into)
```

The binding directory must also exist in that checkout already.
The generator does not create it.

```text
$ ROCM_LIBRARIES=~/rocm-libraries ./gen.sh --overwrite rocsparse
...
generate_all.jl: --overwrite: ~/rocm-libraries/bindings/fortran/rocsparse does not exist; this checkout has no Fortran binding for rocsparse yet
```

1. Check that the checkout is on a branch that has `bindings/fortran/` for this library.
2. For a library that has no binding in the checkout yet, run without `--overwrite` and add the directory as described in [Adding a library](@ref).

The check runs before anything is generated, so a refused run writes nothing.

## A function is missing from the module

A C function that takes or returns a struct by value is left out when the module does not define that struct.
A `type(c_ptr)` in its place would not match the calling convention.

```text
┌ Warning: struct passed or returned by value but not emitted, so no Fortran type matches its ABI; the functions are left out (emit the struct with keep_structs): rocrand_set_seed_uint4(seed)
```

With `ROCM_FORTRAN_STRICT=1` this message stops the run.

1. Add the struct to `keep_structs` under `[library]` in `src/<lib>/<lib>.toml`.
   rocRAND does it for the HIP vector type `uint4`.

   ```toml
   keep_structs = ["uint4"]
   ```

2. Regenerate and check that the function is back.

## Julia or its packages cannot be installed

`gen.sh` needs `julia` on the `PATH`.

```text
gen.sh: julia not found: install it, e.g. with juliaup (https://julialang.org/install/)
```

On its first run, `gen.sh` installs the Julia packages of `src/Project.toml` (Clang.jl and its libclang artifact).
This needs network access to the Julia package servers.
Without it, Pkg fails.

```text
ERROR: no registries have been installed. Cannot resolve the following packages:
  `Clang [40e3b903]`
  `Preferences [21216c6a]`
  `Clang_unified_jll [ffc816e1]`
  ...
```

The generator needs Julia 1.11 or newer.
With Julia 1.10, Pkg cannot find a Clang.jl version that fits.

```text
[ Warning: julia version requirement for project not satisfied
ERROR: Unsatisfiable requirements detected for package Clang [40e3b903]:
 ...
 └─restricted by julia compatibility requirements to versions: [0.7.0-0.9.2, 0.16.0-0.18.3] or uninstalled — no versions left
```

1. Install Julia 1.11, 1.12 or 1.13, for example with juliaup.
   With juliaup, `julia --version` shows which channel `gen.sh` will use.
2. Allow access to `pkg.julialang.org`, or set `JULIA_PKG_SERVER` to a mirror your network allows.
3. Run the installation alone to see its full output.

   ```shell
   julia --project=src -e 'using Pkg; Pkg.instantiate()'
   ```

## The first run is slow

The first run installs the packages and downloads the libclang artifact, about 140 MiB.
On the test machine, `./gen.sh rocsparse` with an empty Julia depot took 3 min 35 s.
The same command took about 23 s once the packages were installed.

```text
  Installing known registries into `~/.julia`
       Added `General` registry to ~/.julia/registries
   Installed Clang ───────────── v0.19.3
   ...
   Installed artifact Clang_unified 138.3 MiB
Precompiling packages...
  5 dependencies successfully precompiled in 8 seconds. 29 already precompiled.
```

Each later run still spends time compiling the generator's Julia code, because Julia compiles it again in each process.
A run of all libraries takes several minutes for that reason.
To save time while you work on one library, name it on the command line (`./gen.sh rocsparse`).
`--explain` parses the headers of the library too, so it takes about as long as a generation of that library.
