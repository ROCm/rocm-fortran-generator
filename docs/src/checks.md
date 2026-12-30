# Checks

This page is for contributors who change the generator or a metadata file.
It lists every check, what it proves, what it needs and how long it takes.

The times come from one machine with 16 cores and ROCm 10.3 in `/opt/rocm`, while other jobs ran on it.
Expect them to vary.
Each Julia command also loads the packages first.
Run `julia --project=src -e 'using Pkg; Pkg.instantiate()'` once before the first check.

## At a glance

| Command | What it checks | Needs | Time | In CI |
|---|---|---|---|---|
| `julia --project=src src/test/runtests.jl` | the unit tests of the generator | Julia | 1.5 min | yes, Julia 1.11, 1.12 and 1.13 |
| `julia --project=src src/test/compile_golden.jl` | the module of a small fixture header compiles | Julia, gfortran or amdflang | 1 min | yes, gfortran and amdflang |
| `julia --project=src src/test/array_ifaces.jl` | the array-interface settings agree | Julia, gfortran | 5 min | yes |
| `bash src/test/gen_sh.sh` | the options and errors of `gen.sh` | Julia | 2 min | yes |
| `./gen.sh` then `bash check_mods.sh` | the real modules compile | Julia, ROCm headers, gfortran or amdflang | 12 min and 1.5 min | no |
| `bash check_compilers.sh` | the real modules compile with every compiler installed | the modules, any Fortran compiler | depends on the compilers | no |
| `bash tests/run_all.sh` | end-to-end programs build, and run and print `PASSED` | the modules, ROCm, gfortran, and a GPU to run | 1 min to build | no |

None of the CI checks needs ROCm or a GPU.
Clang.jl ships its own libclang, and the fixtures in `src/test/fixtures/` are self-contained.
The checks that need ROCm stay local.
Run them before you open a pull request that changes the generated output.

## What CI runs

`.github/workflows/tests.yml` runs on every push to `main` and every pull request.

- The `test` job runs on Ubuntu 24.04 with Julia 1.11, 1.12 and 1.13.
  Each Julia version has its own pinned manifest, `src/Manifest-v<minor>.toml`.
  The job installs gfortran and runs `runtests.jl`, `compile_golden.jl`, `array_ifaces.jl` and `gen_sh.sh`, in that order.
- The `amdflang` job installs amdflang from the latest TheRock release (`rocm-sdk-core`) and runs `compile_golden.jl` with `FC=amdflang`.

No CI job generates against real ROCm headers or compiles a real module.

## Unit tests

```
$ julia --project=src src/test/runtests.jl
...
Test Summary: | Pass  Total     Time
generator     |  670    670  1m11.9s
```

`src/test/runtests.jl` tests the pieces of `src/common/` one by one.
It covers the type mapping, the metadata loader and its errors, the header sources of `generate_all.jl`, the doc-comment check and the line formatting.
It also parses the fixture headers and compares the result with what is expected.
A failure prints the test set, the file and line, and the expression that failed.

```
header sources (generate_all.jl selection): Test Failed at ~/rocm-fortran-generator/src/test/runtests.jl:1394
  Expression: rest == [out] && (selected_libs(s) == ["hip", "roctx", "rccl"] && s.installed == "")
```

A rule added to `src/common/` needs a test here.

## Golden compile

```
$ julia --project=src src/test/compile_golden.jl
...
[ Info: gfortran -fsyntax-only OK: mini.F90  (no guards) -std=f2003
[ Info: gfortran -fsyntax-only OK: mini.F90  -DUSE_ASSUMED_SHAPE -std=f2008
[ Info: gfortran -fsyntax-only OK: mini.F90  -DUSE_ASSUMED_SHAPE -DUSE_ASSUMED_RANK -std=f2018
Test Summary:                         | Pass  Total  Time
no generated line exceeds 132 columns |    1      1  0.8s
Test Summary:                                       | Pass  Total  Time
generated Fortran compiles (gfortran -fsyntax-only) |    3      3  0.8s
```

`compile_golden.jl` generates the module of the fixture `src/test/fixtures/mini/`.
It checks that no line passes 132 columns, then runs `-fsyntax-only` under each array setting.
gfortran holds each setting to its standard, Fortran 2003, 2008 or 2018.
`FC=amdflang` uses amdflang, which accepts only `-std=f2018`.

## Array-interface settings

```
$ julia --project=src src/test/array_ifaces.jl
...
Test Summary:                 | Pass  Total     Time
ROCM_FORTRAN_ARRAY_INTERFACES |   39     39  4m40.3s
```

`ROCM_FORTRAN_ARRAY_INTERFACES` selects which array overloads a module holds.
`array_ifaces.jl` generates the fixture once per setting, each in its own process.
It checks that a module generated with one setting equals the `all` module preprocessed with that setting's macro.
A difference means a form sits under the wrong macro.
This is the slowest CI check, because each setting starts a new Julia process.

## `gen.sh` options

```
$ bash src/test/gen_sh.sh
PASS  ./gen.sh --help
PASS  ./gen.sh --foo
PASS  env ROCM_INCLUDE=/tmp/tmp.KFNk0Hjf9b/include ROCM_LIBRARIES=/tmp/tmp.KFNk0Hjf9b/rocm-libraries ./gen.sh rocblass
...
PASS  env ROCM_INCLUDE=/tmp/tmp.KFNk0Hjf9b/empty ./gen.sh --explain rocblas_srot_64
...
```

`gen_sh.sh` runs `gen.sh` with skeleton checkouts and a skeleton include directory.
Its 20 cases check the exit codes and messages of `gen.sh`, the library selection, `--overwrite` and `--explain`.
Every case stops before a real header is parsed.
Only `--explain` parses a fixture `rocblas.h`.

## Real modules

These checks need the ROCm headers, by default in `/opt/rocm/include`.
First generate every module, as [Getting started](@ref) shows.
A full run took 12 minutes here.
Each library runs in its own Julia process, which compiles the generator code again.

```
$ ./gen.sh
...
==> done. ~/rocm-fortran-generator/fortran is a build artifact; see ~/rocm-fortran-generator/fortran/.provenance
    compile it with: bash check_mods.sh
```

Then compile each module three times, once per array setting.

```
$ FC=gfortran bash check_mods.sh
15 source dirs

== -DUSE_ASSUMED_SHAPE=1 (-std=f2008)
PASS  hip
...
-DUSE_ASSUMED_SHAPE=1: 15 passed, 0 failed
...
-DUSE_ASSUMED_RANK=1: 15 passed, 0 failed
...
no macro: 15 passed, 0 failed

Results: 0 failed across the three configurations
```

`check_mods.sh` compiles but does not link.
`FC=amdflang` uses amdflang.
`ROCM_FORTRAN_DIR=<dir>` compiles only the modules under `<dir>`, which is how [Adding a library](@ref) checks one new module.

`bash check_compilers.sh` compiles the modules with every Fortran compiler it finds.
It tries gfortran, amdflang, LLVM flang, nvfortran, ifx, ifort, lfortran, nagfor and the Cray compiler, and skips those that are missing.

## End-to-end tests

`bash tests/run_all.sh` builds three programs against the modules in `fortran/`.
They are a HIP kernel launch (`vecadd`), a rocBLAS SAXPY and a hipBLAS DGEMM.
When `rocminfo` shows an AMD GPU, the script also runs them, and each must print `PASSED`.
Without a GPU it only builds and links them.

The build alone took 1 minute here.
`bash tests/build.sh tests/rocblas_saxpy.f90 rocblas` builds one program without running it.
