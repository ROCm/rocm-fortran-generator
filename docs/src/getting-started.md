# Getting started

This page takes you from nothing to two compiled Fortran modules in about five minutes.
Follow it once before you regenerate a binding for a monorepo.

The outputs come from ROCm 10.3 installed in `/opt/rocm`, Julia 1.13 and gfortran 13.3, on Linux.

## Requirements

| You need | Why | Notes |
|---|---|---|
| Linux | The scripts are Bash. | |
| Julia 1.11, 1.12 or 1.13 | The generator is a Julia program. | Each version has its pinned `src/Manifest-v<version>.toml`. CI tests the three. |
| The C headers of the libraries | The generator reads them. | An installed ROCm (`/opt/rocm/include` by default), or checkouts of rocm-systems and rocm-libraries. See [Regenerating](@ref). |
| gfortran or amdflang | `check_mods.sh` compiles the modules with it. | Only to check the result. |

You do not need Clang or LLVM on the machine.
Clang.jl brings its own build of libclang, and the first run installs it.
You do not need a GPU.

## First run

1. Install Julia with juliaup, the official installer.

   ```bash
   curl -fsSL https://install.julialang.org | sh
   ```

   Open a new shell and check the version.

   ```
   $ julia --version
   julia version 1.13.2
   ```

   If your default Julia is older than 1.11, add a newer one with `juliaup add 1.13` and make it the default with `juliaup default 1.13`.

2. Get the generator.

   ```bash
   git clone https://github.com/ROCm/rocm-fortran-generator.git
   cd rocm-fortran-generator
   ```

3. Check that the headers are there.

   ```
   $ cat /opt/rocm/.info/version
   10.3.0
   $ ls /opt/rocm/include/rocfft/rocfft.h /opt/rocm/include/rocprofiler-sdk-roctx/roctx.h
   /opt/rocm/include/rocfft/rocfft.h
   /opt/rocm/include/rocprofiler-sdk-roctx/roctx.h
   ```

   If your ROCm is elsewhere, set `ROCM_INCLUDE` to its `include` directory in the next step.

4. Generate two small libraries, ROCTx and rocFFT.

   ```
   $ ./gen.sh roctx rocfft
   ==> generating into ~/rocm-fortran-generator/fortran
   [ Info: Parsing: /opt/rocm/include/rocfft/rocfft.h
   [ Info: Parsing headers...
   [ Info: Found 33 rocfft_* functions
   ...
   [ Info: Wrote rocfft.F90 to ~/rocm-fortran-generator/fortran/rocm-libraries/rocfft
   ...
   ┌ Warning: No success constant found for roctx, no check helper
   └ @ Main ~/rocm-fortran-generator/src/common/assemble.jl:104
   [ Info: Wrote roctx.F90 to ~/rocm-fortran-generator/fortran/rocm-systems/roctx
   [ Info: rocm-fortran-generator 1.0.0
   [ Info: Headers: installed /opt/rocm/include (HIP 7.18.26481)
   ...
   [ Info: Done. Modules written to ~/rocm-fortran-generator/fortran

   ==> done. ~/rocm-fortran-generator/fortran is a build artifact; see ~/rocm-fortran-generator/fortran/.provenance
       compile it with: bash check_mods.sh
   ```

   The warning is expected. ROCTx has no status type, so its module has no check routine.

   On the first run, `gen.sh` installs the Julia dependencies before it generates anything.
   That took 3 minutes in a clean Julia depot. It downloads 138 MiB and uses 1.2 GB of disk in `~/.julia`.
   After that, this step took 56 seconds.

5. Look at the output.

   ```
   $ find fortran -type f | sort
   fortran/.provenance
   fortran/rocm-libraries/rocfft/rocfft.F90
   fortran/rocm-systems/roctx/roctx.F90
   ```

6. Compile the modules.

   ```
   $ FC=gfortran bash check_mods.sh
   2 source dirs

   == -DUSE_ASSUMED_SHAPE=1 (-std=f2008)
   PASS  rocfft
   PASS  roctx
   -DUSE_ASSUMED_SHAPE=1: 2 passed, 0 failed

   == -DUSE_ASSUMED_RANK=1 (-std=f2018)
   PASS  rocfft
   PASS  roctx
   -DUSE_ASSUMED_RANK=1: 2 passed, 0 failed

   == no array-interface macro (-std=f2003)
   PASS  rocfft
   PASS  roctx
   no macro: 2 passed, 0 failed

   Results: 0 failed across the three configurations
   ```

   `check_mods.sh` compiles each module three times, once for each way of compiling it described below.
   With gfortran it also holds each build to a Fortran standard. It does not link anything.
   With `FC=amdflang` every build uses `-std=f2018`.

7. Generate everything.

   ```bash
   ./gen.sh
   FC=gfortran bash check_mods.sh
   ```

   Without a library name, `gen.sh` generates the 15 libraries.
   On a 16-core machine under load, this took 18 minutes for `gen.sh` and 94 seconds for `check_mods.sh`.
   The largest modules are rocSOLVER, rocBLAS and hipBLAS, with about 165,000 lines each.

## Where the output goes

`gen.sh` writes into `fortran/` in the generator directory. Git ignores that directory.
Set `ROCM_FORTRAN_OUT` to write somewhere else.

Each library gets one directory and one module file, named after the library.

- `fortran/rocm-systems/<name>/<name>.F90` for `hip`, `roctx` and `rccl`
- `fortran/rocm-libraries/<name>/<name>.F90` for the math libraries
- `fortran/.provenance` for what produced them

A run rewrites only the libraries it generates. The other directories keep their modules.
[The provenance file](@ref) explains `.provenance`.

These modules are a build artifact. The committed bindings live in rocm-systems and rocm-libraries.
To update them, see [Regenerating one library in a checkout](@ref).

## The three ways to compile a module

A module has interfaces that take C pointers and overloads that take Fortran arrays.
The array overloads come in two kinds, and the module picks one when it is compiled.

Here is the C function `rocfft_plan_create` and the part of its interface that chooses.

```c
ROCFFT_EXPORT rocfft_status rocfft_plan_create(rocfft_plan*                  plan,
                                               rocfft_result_placement       placement,
                                               rocfft_transform_type         transform_type,
                                               rocfft_precision              precision,
                                               size_t                        dimensions,
                                               const size_t*                 lengths,
                                               size_t                        number_of_transforms,
                                               const rocfft_plan_description description);
```

```fortran
#ifdef USE_ASSUMED_RANK
    module procedure rocfft_plan_create_assumed_rank
#else
#ifdef USE_ASSUMED_SHAPE
    module procedure &
      rocfft_plan_create_rank_0,&
      rocfft_plan_create_rank_1
#endif
#endif
  end interface
```

| Defined when compiling | You get | Standard |
|---|---|---|
| `USE_ASSUMED_SHAPE` | One overload per rank, such as `rocfft_plan_create_rank_1` with `lengths` as `dimension(:)` | Fortran 2008 |
| `USE_ASSUMED_RANK` | One overload with `dimension(..)` for every rank | Fortran 2018 |
| neither | Only the C-pointer interfaces and the typed forms | Fortran 2003 |

`USE_ASSUMED_RANK` wins when both are defined.
The guards need the preprocessor, for example `gfortran -cpp`. Files ending in `.F90` are preprocessed by default.

`ROCM_FORTRAN_ARRAY_INTERFACES` can write modules with only one kind and no guards.
See [Environment variables](@ref).
[What the generator produces](@ref) describes every form in the module.
