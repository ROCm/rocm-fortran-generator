# Adding a library

This page is for contributors who want the generator to bind a ROCm library it does not cover yet.
It adds rocm-core, the smallest C API in ROCm, from start to end.
Every output below comes from a real run against ROCm 10.3 installed in `/opt/rocm`.

rocm-core ships `librocm-core.so` and the header `rocm-core/rocm_version.h`.
The header declares one enum, three version macros and two functions.

```c
typedef enum {
	VerSuccess=0,
	VerIncorrectParameters,
	VerMemoryAllocationFailed,
	VerValuesNotDefined,
	VerErrorMAX		//This should always be last value in the enumerations
} VerErrors;
LIB_API_PUBLIC VerErrors getROCmVersion(unsigned int* Major, unsigned int* Minor, unsigned int* Patch) ATTRIBUTE_NON_NULL ;
LIB_API_PUBLIC VerErrors printBuildInfo();
```

A library needs three files in `src/<lib>/` and one entry in `src/common/header_sources.jl`.
The library name is also the name of the Fortran module.
A Fortran name cannot hold a dash, so the library is called `rocm_core`.

## Step by step

1. Find the header the generator will parse.
   The generator parses exactly one header per library, `<include>/<subdir>/<file>`.

   ```
   $ ls /opt/rocm/include/rocm-core
   rocm_getpath.h  rocm_version.h
   ```

   Here `subdir` is `rocm-core` and `file` is `rocm_version.h`.
   For a library with an umbrella header, pick that one.

2. Create `src/rocm_core/rocm_core.toml`, the library configuration.

   ```toml
   [general]
   name = "rocm_core"

   [library]
   # The functions have no common prefix. Take all, then keep the two by name.
   prefix = ""
   function_prefixes = ["getROCmVersion", "printBuildInfo"]
   # The header directory is rocm-core. A Fortran module name cannot have a dash.
   own_headers = ["rocm-core"]

   [headers]
   subdir = "rocm-core"
   file   = "rocm_version.h"
   ```

   Most libraries need only `name`, `prefix` and maybe `[headers]`.
   rocm-core needs two more keys.
   Its two functions share no prefix, so `prefix` is empty and `function_prefixes` names them.
   Its header directory `rocm-core` differs from the library name, so `own_headers` gives the marker that finds its enums and macros.
   [The `<lib>.toml` keys](@ref) lists every key.

3. Create `src/rocm_core/generator.jl`.
   Copy `src/roctx/generator.jl` and change the names in its comments.
   Below the license header, the file reads as follows.

   ```julia
   # Fortran bindings for rocm-core, the ROCm version query (rocm-core/rocm_version.h).
   #
   # Usage (from the repo root):
   #   julia --project=src src/rocm_core/generator.jl [include_dir] [output_dir]

   include("../common/fortran_gen.jl")

   # `run` is run_library_generator, or library_funcs to parse without generating
   # (explain_metadata.jl).
   function main(run = run_library_generator)
     # Everything is configured in rocm_core.toml.
     run(@__DIR__)
   end

   if abspath(PROGRAM_FILE) == @__FILE__
     main()
   end
   ```

   A library whose header needs extra Clang flags passes hooks to `run`.
   See [The `generator.jl` hooks](@ref).

4. Create `src/rocm_core/metadata/rocm_core.toml`, the metadata file.
   Start with the format line only.

   ```toml
   # Copyright (C) 2026 Advanced Micro Devices, Inc. All rights reserved.
   # SPDX-License-Identifier: MIT
   #
   # What the rocm_core C header cannot express, beyond the defaults the generator
   # derives from it. There is one table per C function. See "Fixing a binding" in
   # the generator documentation. `gen.sh --explain <function>` shows what applies.

   format = 1
   ```

5. Register the library in `src/common/header_sources.jl`.
   Add it to `LIBS`.
   Then tell `proj_of` its header directory and `repo_of` its upstream repository.
   rocm-core lives in rocm-systems.

   ```diff
      "roctx",
      "rccl",
   +  "rocm_core",
    ]
   ...
    proj_of(lib) = lib in ("hipfftxt", "hipfftw") ? "hipfft" :
   -               lib == "roctx" ? "rocprofiler-sdk-roctx" : lib
   +               lib == "roctx" ? "rocprofiler-sdk-roctx" :
   +               lib == "rocm_core" ? "rocm-core" : lib
   ...
   -repo_of(lib) = lib in ("hip", "roctx", "rccl") ? "rocm-systems" : "rocm-libraries"
   +repo_of(lib) = lib in ("hip", "roctx", "rccl", "rocm_core") ? "rocm-systems" : "rocm-libraries"
   ```

   `lib_include` in the same file says where a checkout keeps the headers.
   A rocm-systems checkout has only the template `rocm_version.h.in`, which the rocm-core build fills in.
   This example therefore returns `nothing` for it.
   Read [Reading the headers from a checkout](@ref) before you open a pull request.

   ```diff
      elseif lib == "rccl"
        return rccl_checkout_include(s.systems)
   +  elseif lib == "rocm_core"
   +    # A checkout has only rocm_version.h.in, which rocm-core's build fills in.
   +    return nothing
   ```

6. Generate the module.

   ```
   $ ./gen.sh rocm_core
   ==> generating into ~/rocm-fortran-generator/fortran
   [ Info: rocm-fortran-generator 1.0.0
   [ Info: Headers: installed /opt/rocm/include (HIP 7.18.26481)
   [ Info: ============================================================
   [ Info: Generating rocm_core …
   [ Info:   include : /opt/rocm/include
   [ Info:   output  : ~/rocm-fortran-generator/fortran/rocm-systems/rocm_core
   [ Info: Parsing: /opt/rocm/include/rocm-core/rocm_version.h
   [ Info: Parsing headers...
   [ Info: Found 2 * functions
   [ Info: Found 1 enums
   [ Info: Found 3 #define constants
   [ Info: Found 0 derived types
   [ Info:   metadata: ~/rocm-fortran-generator/src/rocm_core/metadata/rocm_core.toml
   [ Info: Wrote rocm_core.F90 to ~/rocm-fortran-generator/fortran/rocm-systems/rocm_core
   [ Info: ============================================================
   [ Info: Done. Modules written to ~/rocm-fortran-generator/fortran
   ```

   Check the counts against the header.
   `rocm_version.h` declares two functions, one enum and three integer macros.
   The string macro `ROCM_BUILD_INFO` is not emitted.
   The `*` in `Found 2 * functions` stands for the empty prefix.

7. Read the module, `fortran/rocm-systems/rocm_core/rocm_core.F90`.
   The enum and the macros come out as follows.

   ```fortran
   module rocm_core
     use, intrinsic :: iso_c_binding
     implicit none

     ! VerErrors
     enum, bind(c)
       enumerator :: VerSuccess = 0
       enumerator :: VerIncorrectParameters = 1
       enumerator :: VerMemoryAllocationFailed = 2
       enumerator :: VerValuesNotDefined = 3
       enumerator :: VerErrorMAX = 4
     end enum

     integer(c_int), parameter :: ROCM_VERSION_MAJOR = 10
     integer(c_int), parameter :: ROCM_VERSION_MINOR = 3
     integer(c_int), parameter :: ROCM_VERSION_PATCH = 0
   ```

   The module also holds `rocm_coreCheck`, which stops the program on a status other than `VerSuccess`.

   Then compare each function with its C prototype.

   ```c
   VerErrors getROCmVersion(unsigned int* Major, unsigned int* Minor, unsigned int* Patch);
   ```

   ```fortran
       function getROCmVersion_rank_1(Major,Minor,Patch)
         implicit none
         integer(kind(VerSuccess)) :: getROCmVersion_rank_1
         integer(c_int),target,dimension(:) :: Major
         integer(c_int),target,dimension(:) :: Minor
         integer(c_int),target,dimension(:) :: Patch
   ```

   This form is wrong.
   `getROCmVersion` writes one value to each argument, but the generator took each `unsigned int*` for an array.
   The generator takes an integer output for one value only in getters, whose name holds `_get` or `Get`.
   `getROCmVersion` starts with a lower-case `get`.

8. Fix the binding in the metadata file.
   Add a table for the function to `src/rocm_core/metadata/rocm_core.toml`.

   ```toml
   # getROCmVersion writes one value to each argument, which the defaults take for an array.
   [getROCmVersion]
   Major = "scalar-host"
   Minor = "scalar-host"
   Patch = "scalar-host"
   ```

   Check what applies with `--explain`.

   ```
   $ ./gen.sh --explain getROCmVersion
   getROCmVersion: ~/rocm-fortran-generator/src/rocm_core/metadata/rocm_core.toml
     [getROCmVersion]
       Major = "scalar-host"
       Minor = "scalar-host"
       Patch = "scalar-host"
   ```

   Run `./gen.sh rocm_core` again.
   The two array forms are replaced by one form that takes three scalars.

   ```fortran
       function getROCmVersion_typed(Major,Minor,Patch)
         implicit none
         integer(kind(VerSuccess)) :: getROCmVersion_typed
         integer(c_int),target :: Major
         integer(c_int),target :: Minor
         integer(c_int),target :: Patch
         !
         getROCmVersion_typed = getROCmVersion_(c_loc(Major),c_loc(Minor),c_loc(Patch))
       end function
   ```

   [Fixing a binding](@ref) and [The metadata file](@ref) explain the values.

9. Compile the module under the three array settings.

   ```
   $ FC=gfortran ROCM_FORTRAN_DIR=fortran/rocm-systems/rocm_core bash check_mods.sh
   1 source dirs

   == -DUSE_ASSUMED_SHAPE=1 (-std=f2008)
   PASS  rocm_core
   -DUSE_ASSUMED_SHAPE=1: 1 passed, 0 failed

   == -DUSE_ASSUMED_RANK=1 (-std=f2018)
   PASS  rocm_core
   -DUSE_ASSUMED_RANK=1: 1 passed, 0 failed

   == no array-interface macro (-std=f2003)
   PASS  rocm_core
   no macro: 1 passed, 0 failed

   Results: 0 failed across the three configurations
   ```

10. Call the library from Fortran.
    rocm-core runs on the host, so this needs no GPU.

    ```fortran
    program version
      use rocm_core
      implicit none
      integer(c_int) :: major, minor, patch
      call rocm_coreCheck(getROCmVersion(major, minor, patch))
      print '(a,i0,".",i0,".",i0)', "ROCm ", major, minor, patch
    end program
    ```

    ```
    $ gfortran -cpp -c fortran/rocm-systems/rocm_core/rocm_core.F90
    $ gfortran version.f90 rocm_core.o -L/opt/rocm/lib -lrocm-core -Wl,-rpath,/opt/rocm/lib -o version
    $ ./version
    ROCm 10.3.0
    ```

11. Update the unit tests.
    `src/test/runtests.jl` lists the libraries of each repository, so it fails after step 5.

    ```
    $ julia --project=src src/test/runtests.jl
    ...
    header sources (generate_all.jl selection): Test Failed at ~/rocm-fortran-generator/src/test/runtests.jl:1381
      Expression: length(math) == 12 && filter((l->begin
    ...
    header sources (generate_all.jl selection): Test Failed at ~/rocm-fortran-generator/src/test/runtests.jl:1394
      Expression: rest == [out] && (selected_libs(s) == ["hip", "roctx", "rccl"] && s.installed == "")
    ...
    generator                                                                       |  667     2    669  1m19.0s
    ```

    Add the new library to both lists, and test what `lib_include` returns for it.

    ```diff
    -        @test length(math) == 12 && filter(l -> repo_of(l) == "rocm-systems", LIBS) == ["hip", "roctx", "rccl"]
    +        @test length(math) == 12 && filter(l -> repo_of(l) == "rocm-systems", LIBS) == ["hip", "roctx", "rccl", "rocm_core"]
    ...
    -        @test rest == [out] && selected_libs(s) == ["hip", "roctx", "rccl"] && s.installed == ""
    +        @test rest == [out] && selected_libs(s) == ["hip", "roctx", "rccl", "rocm_core"] && s.installed == ""
    ...
    +        # A checkout has only the template header of rocm-core, so there is none to read.
    +        @test lib_include(s, "rocm_core") === nothing
    ```

    ```
    $ julia --project=src src/test/runtests.jl
    ...
    Test Summary: | Pass  Total     Time
    generator     |  670    670  1m11.9s
    ```

    Then run the other [Checks](@ref).
    A new library that needs a new rule in `src/common/` also needs a unit test for that rule.
    RCCL added the `handle-array` value this way, with its tests, in commit `82b36c7`.

12. Open the pull request, as [Project](@ref) explains.
    The generated module is not committed to this repository.
    It goes to the library's `bindings/fortran/` directory in rocm-systems or rocm-libraries.

## When the first run goes wrong

### Far fewer functions than expected

Check `prefix` and `function_prefixes` against the names in the header, and check the `Parsing:` line.
An empty `prefix` takes every function the parse sees.
Narrow it with `function_prefixes`.

### No enums, no constants and no check routine

The marker in `own_headers` does not match the header path.
Without `own_headers = ["rocm-core"]`, the rocm-core run prints the following.

```
[ Info: Found 2 * functions
[ Info: Found 0 enums
[ Info: Found 0 #define constants
[ Info: Found 0 derived types
[ Info:   metadata: ~/rocm-fortran-generator/src/rocm_core/metadata/rocm_core.toml
┌ Warning: No success constant found for rocm_core, no check helper
```

A marker matches a directory (`/rocm-core/`) or the start of a file name (`/rocm-core-types.h`).

### `--explain` does not find a function

`--explain` finds the library of a function by its `prefix`.
With an empty prefix it finds only the functions that have a table.

```
$ ./gen.sh --explain getROCmVersion
getROCmVersion: no library binds it (no prefix matches)
```

### Clang errors

Any Clang error stops the library.
Add the missing include directories or definitions in `[clang]`, or with `argshook` in `generator.jl`.

## Reading the headers from a checkout

The steps above read the installed headers.
The rocm-systems and rocm-libraries pipelines generate from their checkouts instead (see [Regenerating](@ref)).
With the code of step 5, a run from a rocm-systems checkout fails for rocm-core.

```
$ ROCM_SYSTEMS=$HOME/rocm-systems ./gen.sh rocm_core
...
┌ Error: Include dir not found for rocm_core in rocm-systems checkout /home/amontois/rocm-systems
...
┌ Error: 1 library/libraries FAILED to generate; their previous output in ~/rocm-fortran-generator/fortran is STALE
│   failed =
│    1-element Vector{String}:
│     "rocm_core"
```

A library is ready to merge only when `lib_include` returns a directory for its checkout.
For a plain header, return the include directory of the project in the checkout.
For a header the build makes from a template, write the header into a scratch directory.
RCCL does this in `rccl_checkout_include`, from `src/nccl.h.in` and the version in `makefiles/version.mk`.

## The `<lib>.toml` keys

These are all the keys the code reads.
Only `[general] name` and `[library] prefix` are required.

| Key | Default | Effect |
|---|---|---|
| `[general] name` | required | the library name, the module name, the name of `metadata/<name>.toml` and of the `<name>Check` routine |
| `[library] prefix` | required | only functions whose name starts with it are bound (also the prefix without its trailing `_`) |
| `[library] function_prefixes` | `[]` | when set, only the functions starting with one of them are bound, whatever header declares them (`["hipfftXt", "hipfftMp"]` in hipfftxt) |
| `[library] skip_function_prefixes` | `[]` | functions starting with one of them are not bound, because another library binds them (`["hipfftXt", "hipfftMp"]` in hipfft) or they are deprecated aliases (`["ncclAllToAll"]` in RCCL) |
| `[library] opaque_handles` | `[]` | struct tags never emitted as derived types, because they are handles (`["ncclComm"]` in RCCL) |
| `[library] own_headers` | `[name]` | header-path markers of the files whose enums, structs and macros belong to this library |
| `[library] uses` | `[]` | modules `use`d whole and re-exported, whose enums, constants and types are not declared again (`["hipfft"]` in hipfftxt) |
| `[library] reexport_enums` | `[]` | sibling libraries whose enums are `use`d from the sibling module instead of copied (`["rocblas"]` in rocSOLVER) |
| `[library] keep_structs` | `[]` | HIP vector types to emit anyway, when a function takes one by value (`["uint4"]` in rocRAND) |
| `[library] pointer_mode` | `false` | the handle has a pointer mode, so a `const` pointer named `alpha` or `beta` is `scalar-pointer-mode` (BLAS, SPARSE) |
| `[library] solver_info_handles` | `[]` | handle types of solver routines, whose last integer output is taken for `info` (`["rocblas_handle"]` in rocSOLVER) |
| `[library] string_args` | `false` | `const char*` inputs also take a Fortran string in the `_typed` form (ROCTx) |
| `[library] alias_function_macros` | `false` | bind the documented name of a forwarding macro to its ABI symbol (`roctxMark` to `roctxMarkA` in ROCTx) |
| `[library] enum_rename` | none | `["FROM_", "TO_"]` respells the module's enumerators (`HIPBLAS_` to `HIPSOLVER_` in hipSOLVER) |
| `[library] metadata_dir` | the checkout's `metadata/`, else `src/<name>/metadata/` | the directory of the metadata file, which wins over the one `generate_all.jl` passes |
| `[headers] subdir` | `name` | the directory of the header under the include directory |
| `[headers] file` | `<subdir>.h` | the header parsed, looked up in `<include>/<subdir>/` and then in `<include>/` |
| `[clang] defines` | `[]` | `-D` definitions for the parse |
| `[clang] extra_include_dirs` | `[]` | `-I` directories, relative to the include directory, skipped when missing |
| `[clang] extra_args` | `[]` | other Clang arguments |
| `[check] success` | detected | the status constant that means success, for the check routine (`"ncclSuccess"` in RCCL) |
| `[check] name` | `<name>Check` | the name of the check routine (`"ncclCheck"` in RCCL) |

Without `[check] success`, the generator looks for an enumerator whose name ends in `success`.
It prefers one that starts with the library name and equals 0.
rocm-core gets `VerSuccess` this way, so its configuration has no `[check]` section.

## The `generator.jl` hooks

Most generators call `run_library_generator(@__DIR__)` with no keyword.
Seven pass keywords, those of `hip`, `rocblas`, `hipblas`, `rocsolver`, `hipfftxt`, `rocrand` and `hiprand`.
Read one of them before you write your own.

| Keyword | Type | Use |
|---|---|---|
| `headers` | `include_dir -> Vector{String}` | finds the header itself instead of `[headers]`, and logs its own `Parsing:` line |
| `include_dir` | `String` | the include directory when the command line gives none (default `/opt/rocm/include`) |
| `argshook` | `(args, include_dir, headers) -> nothing` | adds Clang arguments (hipfftxt adds include directories) |
| `funcfilter` | `funcs -> funcs` | drops functions after the count is logged |
| `extra_generics`, `extra_wrappers`, `extra_procs` | passed to `gen_files` | add hand-shaped generics to the module (HIP memory, BLAS Set/Get) |

See [Internals](@ref) for what happens inside `run_library_generator`.
