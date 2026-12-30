# Internals

This page is for contributors who change the generator itself.
To fix one binding, see [Fixing a binding](@ref) instead.
To add a library, see [Adding a library](@ref).

The generator is a set of Julia scripts, not a Julia package.
Each script `include`s the files it needs from `src/common/`.

## How a run goes

```text
gen.sh                         checks options and checkouts, runs Pkg.instantiate
 │                             (--explain runs src/explain_metadata.jl instead)
 ▼
src/generate_all.jl            picks the libraries and their header directories
 │                             (header_sources.jl), writes .provenance at the end
 │
 ├─► one Julia process per library ─────────────────────────────────────────┐
 │                                                                          │
 │   src/<lib>/generator.jl    reads src/<lib>/<lib>.toml                   │
 │    │                        calls run_library_generator                  │
 │    ▼                                                                     │
 │   parsing                   clang_args.jl    finds the header, builds    │
 │    │                                         the Clang arguments, parses │
 │    │                        clang_frontend.jl walks the parse tree       │
 │    │                        type_mapping.jl  maps each C type            │
 │    ▼                                                                     │
 │   IR                        ir.jl            FuncInfo, ArgInfo,          │
 │    │                                         EnumInfo, StructInfo        │
 │    ▼                                                                     │
 │   metadata                  metadata.jl      loads metadata/<lib>.toml,  │
 │    │                                         applies the defaults        │
 │    │                        doc_check.jl     compares with the doc       │
 │    │                                         comments                    │
 │    │                        assemble.jl      gen_files decides what the  │
 │    │                                         module holds                │
 │    ▼                                                                     │
 │   emitters                  emit_files.jl    the module and its parts    │
 │    │                        emit.jl          interfaces and wrappers     │
 │    │                        hip_generics.jl  HIP memory generics (hip)   │
 │    │                        blas_generics.jl BLAS Set/Get (rocblas,      │
 │    │                                         hipblas)                    │
 │    ▼                                                                     │
 │   <output>/<repo>/<lib>/<lib>.F90                                        │
 └──────────────────────────────────────────────────────────────────────────┘
 ▼
<output>/.provenance           libraries, header sources, HIP version,
                               metadata source, array setting, generator commit
```

In more detail, a run goes as follows.

1. `gen.sh` checks its options and the checkout variables, then runs `src/generate_all.jl`.
2. `src/generate_all.jl` calls `header_sources` and `run_libs` in `src/common/header_sources.jl`.
   They turn `ROCM_SYSTEMS`, `ROCM_LIBRARIES` and the include directory into a list of libraries, each with its include directory and metadata directory.
   A bad combination stops the run before any library is generated.
3. For each library, `generate_all.jl` starts `julia src/<lib>/generator.jl <include> <output>`.
   It passes `ROCM_FORTRAN_METADATA_DIR` and `ROCM_FORTRAN_HIP_INCLUDE` in the environment.
4. `generator.jl` includes `src/common/fortran_gen.jl` and calls `run_library_generator` in `clang_args.jl`.
5. `parse_library` reads `<lib>.toml`, finds the one header, builds the Clang arguments and parses the header in C mode.
   Any Clang error stops the library.
   `clang_frontend.jl` then collects the functions, enums, macros, structs and typedef aliases into the types of `ir.jl`.
6. `gen_files` in `assemble.jl` loads the metadata and checks it against the functions.
   It applies the defaults from the C signature, then the tables of the metadata file.
7. `emit_files.jl` and `emit.jl` write `<lib>.F90`.
   The HIP generator adds the memory generics of `hip_generics.jl`.
   The rocBLAS and hipBLAS generators add the Set/Get generics of `blas_generics.jl`.
8. Back in `generate_all.jl`, `--overwrite` copies the module into its checkout.
   When every library is done, `.provenance` is written.
   A library that failed makes the run exit with status 1.

## The files of `src/common`

`fortran_gen.jl` includes the files marked "engine", in the order below.
The other files are included where the table says.

| File | Included by | Role |
|---|---|---|
| `fortran_gen.jl` | every `generator.jl`, `explain_metadata.jl` | includes the engine files, in dependency order |
| `ir.jl` | engine | the intermediate representation (`ArgInfo`, `FuncInfo`, `EnumInfo`, `StructInfo`) |
| `settings.jl` | engine | `ROCM_FORTRAN_ARRAY_INTERFACES`, the layout width `FORTRAN_MAX_COL` (100), `GEN_ROOT` |
| `metadata.jl` | engine | the loader and validator of `metadata/<lib>.toml`, the defaults from the C signature, `LibMeta` |
| `config.jl` | engine | the global collectors the parse fills, and `reset_generator_state!` |
| `doc_check.jl` | engine | reads the doc comments of the headers and warns when they disagree with the metadata |
| `format.jl` | engine | wraps long Fortran lines with `&` continuations, aiming at `FORTRAN_MAX_COL` and never past 132 columns when a break point exists |
| `type_mapping.jl` | engine | maps a C type to a Fortran type (`cltype_to_fortran`) |
| `clang_frontend.jl` | engine | walks the parse tree (`collect_funcs`, `collect_enums`, `collect_macros`, `collect_structs`), renames reserved dummy names |
| `emit.jl` | engine | the `bind(c)` interfaces, the typed, rank and string wrappers, and the choice between array tiers |
| `license.jl` | engine | the license banner at the top of each module |
| `emit_files.jl` | engine | the module itself, enums, derived types, interface blocks and the check routine |
| `assemble.jl` | engine | `gen_files`, which loads the metadata and decides what the module holds |
| `clang_args.jl` | engine | finds the header, builds the Clang arguments, `parse_library` and `run_library_generator` |
| `header_sources.jl` | `generate_all.jl`, `explain_metadata.jl` | the list of libraries and where each reads its headers and metadata |
| `hip_generics.jl` | `src/hip/generator.jl` | the typed generics of `hipMalloc`, `hipFree`, `hipMemcpy`, `hipHostRegister` and their relatives |
| `blas_generics.jl` | `src/rocblas/generator.jl`, `src/hipblas/generator.jl` | the array generics of the Set/Get Vector and Matrix helpers |

Outside `src/common`, `src/explain_metadata.jl` implements `gen.sh --explain`.

## Where to make a change

| If you want to | Edit | Then test in |
|---|---|---|
| change which libraries a run generates, or where it reads headers | `src/common/header_sources.jl` | `runtests.jl`, `gen_sh.sh` |
| add a `gen.sh` option | `gen.sh`, `src/generate_all.jl` | `src/test/gen_sh.sh` |
| pass a Clang flag to every library | `make_clang_args` in `clang_args.jl` | `runtests.jl` |
| pass a Clang flag to one library | `[clang]` in `src/<lib>/<lib>.toml` | `./gen.sh <lib>` |
| map a C type differently | `type_mapping.jl` | `runtests.jl` (fixture `alltypes.h`) |
| skip or rename a function, argument or enum when parsing | `clang_frontend.jl` | `runtests.jl` |
| add a metadata value | `metadata.jl` (the value lists and the validation), then the emitter that uses it | `runtests.jl`, page [The metadata file](@ref) |
| change a default the generator takes from the C signature | `signature_defaults` in `metadata.jl` | `runtests.jl`, `./gen.sh --explain` |
| change a doc-comment warning | `doc_check.jl` | `runtests.jl` |
| change an interface or a wrapper | `emit.jl` | `compile_golden.jl`, `array_ifaces.jl` |
| change the layout of a module, its enums, types or check routine | `emit_files.jl` | `compile_golden.jl`, `check_mods.sh` |
| change the HIP memory generics | `hip_generics.jl` | `array_ifaces.jl`, `check_mods.sh` |
| change the BLAS Set/Get generics | `blas_generics.jl` | `runtests.jl`, `check_mods.sh` |
| change line wrapping | `format.jl` | `runtests.jl`, `compile_golden.jl` |
| fix one binding | `src/<lib>/metadata/<lib>.toml` | `./gen.sh --explain`, `check_mods.sh` |

[Checks](@ref) says how to run each test.

## Known limitations

### No nullable buffers

The metadata value `nullable` applies to one value, one struct, a `struct-array` or a `handle-array`.
It does not apply to a data buffer, so an optional array argument stays required in the array forms.

### No `intent`

The generated interfaces and wrappers declare no `intent`.
Only `string_args` dummies and the hand-shaped HIP memory generics have one.

### No function documentation

The doc comments of the headers are read to check the metadata, but the modules do not carry them.

### One process per library

Each library runs in a new Julia process, which compiles the generator code again.
This keeps the Clang state of one library from leaking into the next, at the cost of time.
A full run takes minutes, most of it in compilation.
