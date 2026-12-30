# Regenerating

This page is for the maintainers who regenerate a binding after its C headers changed.
It shows the three places the generator can read headers from, every setting of `gen.sh`, and what the monorepo CI does with it.

All the outputs below come from ROCm 10.3 in `/opt/rocm` and Julia 1.13, on a machine where the Julia dependencies were already installed.
[Getting started](@ref) covers the first run.
The generator is in `~/rocm-fortran-generator`, and the checkouts of the two monorepos are next to it.

## Choose where the headers come from

`gen.sh` reads the headers from an installed ROCm, from a checkout of a monorepo, or from both monorepos.
The environment variables you set decide which libraries a run can generate.

| You set | The run generates | It reads the headers from |
|---|---|---|
| nothing | all 15 libraries | the installed ROCm, `ROCM_INCLUDE` (default `/opt/rocm/include`) |
| `ROCM_SYSTEMS` | `hip`, `roctx`, `rccl` | the rocm-systems checkout only |
| `ROCM_LIBRARIES` | the 12 math libraries | the rocm-libraries checkout, and HIP from `ROCM_INCLUDE` |
| both | all 15 libraries | the two checkouts only |

Name libraries on the command line to generate only those, for example `./gen.sh roctx rocfft`.
Each name must come from a source the run reads.
Without a name, the run generates every library of the table row.

A checkout does not need a ROCm installation, except for HIP when you set `ROCM_LIBRARIES` alone.
A checkout can be sparse. The generator reads `projects/<project>/library/include/` and `projects/<project>/CMakeLists.txt` in rocm-libraries.
In rocm-systems it reads `projects/hip/include/`, `projects/hip/VERSION`, `projects/clr/hipamd/include/`, `projects/rocprofiler-sdk/source/include/`, `projects/rocprofiler-sdk/CMakeLists.txt`, `projects/rocprofiler-sdk/VERSION` and `projects/rccl/`.

A checkout that has `bindings/fortran/<dir>/metadata/<lib>.toml` brings its own metadata.
That file replaces the generator's `src/<lib>/metadata/<lib>.toml` for the run.
[The metadata file](@ref) explains what it holds.

## From an installed ROCm

1. Run `gen.sh` from the generator directory with the libraries you want.
   `ROCM_FORTRAN_OUT` keeps this run away from the default `fortran/` directory.

   ```
   $ ROCM_FORTRAN_OUT=~/out ./gen.sh roctx rocfft
   ==> generating into ~/out
   [ Info: Parsing: /opt/rocm/include/rocfft/rocfft.h
   [ Info: Parsing headers...
   [ Info: Found 33 rocfft_* functions
   [ Info: Found 6 enums
   ...
   [ Info:   metadata: ~/rocm-fortran-generator/src/rocfft/metadata/rocfft.toml
   [ Info: Wrote rocfft.F90 to ~/out/rocm-libraries/rocfft
   [ Info: Parsing: /opt/rocm/include/rocprofiler-sdk-roctx/roctx.h
   ...
   [ Info: Found 12 roctx* functions
   ...
   ┌ Warning: No success constant found for roctx, no check helper
   └ @ Main ~/rocm-fortran-generator/src/common/assemble.jl:104
   [ Info: Wrote roctx.F90 to ~/out/rocm-systems/roctx
   [ Info: rocm-fortran-generator 1.0.0
   [ Info: Headers: installed /opt/rocm/include (HIP 7.18.26481)
   ...
   [ Info: Done. Modules written to ~/out

   ==> done. ~/out is a build artifact; see ~/out/.provenance
       compile it with: bash check_mods.sh
   ```

   This run took 42 seconds. Each library runs in its own Julia process, so the log lines of the libraries come before the summary.
   The warning about roctx is expected. ROCTx has no status type, so its module has no check routine.

2. Compile the result. `ROCM_FORTRAN_DIR` points `check_mods.sh` at a directory other than `fortran/`.

   ```
   $ FC=gfortran ROCM_FORTRAN_DIR=~/out bash check_mods.sh
   2 source dirs

   == -DUSE_ASSUMED_SHAPE=1 (-std=f2008)
   PASS  rocfft
   PASS  roctx
   -DUSE_ASSUMED_SHAPE=1: 2 passed, 0 failed
   ...
   Results: 0 failed across the three configurations
   ```

## From checkouts

1. Point `ROCM_SYSTEMS` at a rocm-systems checkout, `ROCM_LIBRARIES` at a rocm-libraries checkout, or both.
   Do not set `ROCM_INCLUDE` together with `ROCM_SYSTEMS`.

   ```
   $ ROCM_SYSTEMS=~/rocm-systems ROCM_FORTRAN_OUT=~/out2 ./gen.sh roctx
   ==> generating into ~/out2
   [ Info: Parsing: ~/rocm-systems/projects/rocprofiler-sdk/source/include/rocprofiler-sdk-roctx/roctx.h
   [ Info: generated header: version.h from version.h.in + CMake (PROJECT_VERSION_MAJOR, rocprofiler-sdk_VERSION_MAJOR)
   [ Info: Parsing headers...
   [ Info: Found 13 roctx* functions
   ...
   [ Info:   metadata: ~/rocm-systems/bindings/fortran/roctx/metadata/roctx.toml
   ...
   [ Info: Wrote roctx.F90 to ~/out2/rocm-systems/roctx
   [ Info: rocm-fortran-generator 1.0.0
   [ Info: Headers: rocm-systems checkout ~/rocm-systems (HIP 7.19.0)
   ...
   ```

   The generator writes the headers a checkout only has as templates, such as `version.h`, the way the library's build would.
   For RCCL it writes `rccl/rccl.h` from `projects/rccl/src/nccl.h.in`.
   Here the checkout declares one more ROCTx function than ROCm 10.3, 13 instead of 12.

2. Compile the result as in the previous section.

## Regenerating one library in a checkout

Use this after you change the headers of one library in your checkout and want its module updated in the same checkout.
`--overwrite` copies the generated module into the binding directory of the checkout.

1. Name the library and add `--overwrite`.

   ```
   $ ROCM_LIBRARIES=~/rocm-libraries ./gen.sh --overwrite rocfft
   ==> generating into ~/rocm-fortran-generator/fortran
   [ Info: Parsing: ~/rocm-libraries/projects/rocfft/library/include/rocfft/rocfft.h
   [ Info: generated header: rocfft-export.h (empty export macros)
   ...
   [ Info:   metadata: ~/rocm-libraries/bindings/fortran/rocfft/metadata/rocfft.toml
   [ Info: Wrote rocfft.F90 to ~/rocm-fortran-generator/fortran/rocm-libraries/rocfft
   [ Info: rocm-fortran-generator 1.0.0
   [ Info: Headers: rocm-libraries checkout ~/rocm-libraries, HIP headers from installed /opt/rocm/include (HIP 7.18.26481)
   [ Info: ============================================================
   [ Info: Generating rocfft …
   [ Info:   include : ~/rocm-libraries/projects/rocfft/library/include
   [ Info:   output  : ~/rocm-fortran-generator/fortran/rocm-libraries/rocfft
   [ Info:   copied  : ~/rocm-libraries/bindings/fortran/rocfft/rocfft.F90
   ...
   ```

   The `copied` line names the file that changed in your checkout. This run took 33 seconds.

2. Review the change in the checkout.

   ```
   $ git -C ~/rocm-libraries diff --stat bindings/fortran/rocfft
   ```

   Nothing is printed when the module did not change.

3. Compile the module with `bash check_mods.sh`, which compiles `fortran/` by default.

`--overwrite` needs a checkout, and the binding directory must already exist in it.
It copies a module only after the library generated without error, so a failure leaves the checkout as it was.

The binding directory is `bindings/fortran/<name>/` for every library, except the three hipFFT modules.
They go to `bindings/fortran/hipfft/` as `hipfft.F90`, `hipfftxt.F90` and `hipfftw.F90`.
To regenerate all three in one run, name them all.

```bash
ROCM_LIBRARIES=~/rocm-libraries ./gen.sh --overwrite hipfft hipfftxt hipfftw
```

## Environment variables

`gen.sh` reads these variables. `./gen.sh -h` prints the same list.

| Variable | Default | Effect |
|---|---|---|
| `ROCM_INCLUDE` | `/opt/rocm/include` | The include directory of an installed ROCm. It is not read when `ROCM_SYSTEMS` is set, and setting both is an error. |
| `ROCM_SYSTEMS` | unset | A rocm-systems checkout. The run generates `hip`, `roctx` and `rccl` from it, and the math libraries take HIP from it. |
| `ROCM_LIBRARIES` | unset | A rocm-libraries checkout. The run generates the 12 math libraries from it. |
| `ROCM_FORTRAN_OUT` | `fortran/` in the generator directory | The directory the modules are written to. |
| `ROCM_FORTRAN_STRICT` | unset | `1`, `true` or `yes` turn some metadata warnings into errors. See [Strict mode](@ref). |
| `ROCM_FORTRAN_ARRAY_INTERFACES` | `all` | Which array overloads the modules contain. `all` writes both kinds, each behind a preprocessor guard. `assumed-shape` writes only the per-rank overloads (Fortran 2008), `assumed-rank` only the `dimension(..)` overloads (Fortran 2018), and `none` writes no array overload. |

[Getting started](@ref) explains the preprocessor guards that `all` writes.
`check_mods.sh` reads `FC` (`gfortran` or `amdflang`, default `gfortran`) and `ROCM_FORTRAN_DIR`.

## The provenance file

Each run writes `.provenance` at the top of its output directory.
It says what produced the modules. Here is the file from the checkout run above.

```
libraries:  rocfft
headers:    rocm-libraries checkout ~/rocm-libraries, HIP headers from installed /opt/rocm/include
hip:        7.18.26481
metadata:   checkout metadata/ for rocfft, generator for the others
arrays:     all
generator:  1.0.0 (aa229f7)
```

| Line | Meaning |
|---|---|
| `libraries` | The libraries this run generated. |
| `headers` | Where the headers came from. |
| `hip` | The HIP version read from the headers. |
| `metadata` | Which metadata files were used, from the checkout or from the generator. |
| `arrays` | The value of `ROCM_FORTRAN_ARRAY_INTERFACES`. |
| `generator` | The generator version and commit. |

After a run from an installed ROCm, `headers` reads `installed /opt/rocm/include` and `metadata` reads `generator (src/<lib>/metadata/)`.

## Strict mode

The metadata of a library can stop matching its headers, for example when an argument changes type.
By default the generator warns, ignores the entry and binds the argument as its C declaration says.
With `ROCM_FORTRAN_STRICT=1` the library fails instead.

Here is a metadata entry that does not apply, because `plan` is an opaque handle and not a data buffer.

```toml
[rocfft_plan_destroy]
plan = "always-c-ptr"
```

Without strict mode the run succeeds with a warning.

```
┌ Warning: rocfft.toml: 1 value(s) that do not apply to the C argument (a header that changed, or a variant that inherits a table): their entries are ignored, so these arguments bind as their C declaration says; fix or remove them: rocfft_plan_destroy plan = "always-c-ptr" (not a data buffer: already type(c_ptr) or not a pointer)
```

With strict mode the library fails and `gen.sh` exits with status 1.

```
$ ROCM_LIBRARIES=~/rocm-libraries ROCM_FORTRAN_OUT=~/out3 ROCM_FORTRAN_STRICT=1 ./gen.sh rocfft
...
ERROR: LoadError: ROCM_FORTRAN_STRICT: rocfft.toml: 1 value(s) that do not apply to the C argument ...
...
┌ Error: Failed to generate rocfft: exit code 1
...
┌ Error: 1 library/libraries FAILED to generate; their previous output in ~/out3 is STALE
```

Strict mode also stops the run on a struct passed by value that the generator cannot emit.
An argument name that the function does not have stays a warning, even in strict mode.

```
┌ Warning: roctx.toml: 1 argument name(s) the function does not have:
│   stale_args =
│    1-element Vector{String}:
│     "roctxRangePop message"
```

The monorepo CI runs in strict mode. Run it locally before you open a pull request that touches headers or metadata.

## Errors and exit codes

`gen.sh` exits with 0 when every library generated, 1 when a header source is wrong or a library failed, and 2 on an unknown option.

| Message | Cause |
|---|---|
| `gen.sh: ROCM_INCLUDE cannot be combined with ROCM_SYSTEMS (HIP comes from the checkout)` | Both variables are set. Unset `ROCM_INCLUDE`. |
| `generate_all.jl: --overwrite needs ROCM_LIBRARIES or ROCM_SYSTEMS (a checkout to write into)` | `--overwrite` without a checkout. |
| `generate_all.jl: unknown library notalib (one of: hip rocsparse hipsparse rocblas hipblas rocsolver hipsolver rocfft hipfft hipfftxt hipfftw rocrand hiprand roctx rccl)` | A misspelled library name. |
| `Error: 1 library/libraries FAILED to generate; their previous output in ... is STALE` | A library failed. Its directory still holds the modules of an earlier run. |

## How the monorepo CI uses the generator

rocm-systems and rocm-libraries each have a reusable workflow, `.github/workflows/fortran-bindings.yml`, and one small workflow per binding that calls it.
rocm-systems has `fortran-bindings-hip.yml` and `fortran-bindings-roctx.yml`. RCCL has no workflow yet.
rocm-libraries has one for each of its 10 projects. The hipFFT one generates `hipfft`, `hipfftw` and `hipfftxt` together.

Each job runs on a GitHub runner with no ROCm installed.

1. It does a sparse checkout of the headers and of `bindings/fortran/<dir>/`.
   rocm-libraries also checks out the HIP headers from the `develop` branch of rocm-systems.
2. It checks out the generator at a fixed commit, `GENERATOR_REF` in the workflow.
   A new generator commit reaches the monorepo only when someone updates that value.
3. It installs Julia 1.12 and gfortran.
4. It runs `gen.sh --overwrite <lib>` with `ROCM_FORTRAN_STRICT=1` and the checkouts in `ROCM_SYSTEMS` and `ROCM_LIBRARIES`.
   When the monorepo has no `bindings/fortran/<dir>/` yet, it runs without `--overwrite` and only checks the headers.
   rocSOLVER also generates `rocblas` first, because its module uses the rocBLAS one.
5. It compiles the modules with `check_mods.sh`.

The workflow runs in three cases.

| Trigger | What happens |
|---|---|
| A pull request that changes the library's headers, its metadata or the workflows | The job fails if the headers no longer generate a module that compiles. A difference with the committed module is only reported. |
| Every day at 06:00 UTC | The job regenerates from `develop`. When the module changed, a bot opens or updates a pull request on the branch `fortran-bindings/regenerate-<dir>`. |
| A manual run (`workflow_dispatch`) | Same as the daily run. |

So a header change does not need a regenerated module in the same pull request.
If you want one, run the steps of [Regenerating one library in a checkout](@ref) and commit the module with your change.
