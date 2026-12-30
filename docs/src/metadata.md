# The metadata file

Each library has one metadata file.
It holds the few facts about the C functions that their headers cannot express, such as whether a pointer is one value or an array.
This page is the reference for that file.
For the steps of a fix, start with [Fixing a binding](@ref).

The Fortran excerpts below come from generations against the ROCm 10.3 headers in `/opt/rocm/include`, trimmed with `...`.
The error and warning messages come from real runs on edited copies of the shipped files.

## Where the file is

| Run | File |
|---|---|
| From an installed ROCm (`ROCM_INCLUDE`) | `src/<lib>/metadata/<lib>.toml` in the generator |
| From a checkout (`ROCM_LIBRARIES` or `ROCM_SYSTEMS`) | the checkout's own `metadata/<lib>.toml` next to the module when it exists, otherwise the generator's file |

In a rocm-systems checkout the directory is `bindings/fortran/<lib>/metadata/`.
In a rocm-libraries checkout it is `bindings/fortran/<proj>/metadata/`.
`--explain` prints the path of the file it read.

A missing file, or one with only comments, means no metadata.
The C declarations alone then decide every binding.

As soon as the file has an entry, its first line must be `format = 1`.
This number is the version of the file format, not of the generator.

## Choosing a value

Read the documentation of the argument in the C header, find its row, and write the value of that row.
Run `./gen.sh --explain <c-function>` first, because a default may already give the right value (see [What the generator decides on its own](@ref)).

| The C argument is | Value |
|---|---|
| a pointer to one value that the host reads or writes | `scalar-host` |
| a pointer to one value that a kernel writes in device memory, like an `info` | `scalar-device` |
| a pointer to one value in host or device memory, as the handle's pointer mode says | `scalar-pointer-mode` |
| an array that a default takes for one value | `buffer` |
| a pointer to a C struct that is an array of structs | `struct-array` |
| a pointer to an opaque handle that is an array of handles | `handle-array` |
| a function (a kernel) declared `void*` | `function-pointer` |
| a pointer that C must receive by value, though Fortran would pass it by reference | `by-value` |
| an array of pointers (`T* x[]`) where callers pass one pointer variable | `by-reference` |
| a data buffer whose rank in the array forms is not its natural rank | `1d`, `2d` or `3d` |
| a data buffer whose rank depends on the call, like the data of an FFT | `any-rank` |
| a pointer to one value, to one struct, or an array of structs or handles, that may be NULL | `nullable` |
| a data buffer that must stay `type(c_ptr)` in every form, for example because it may be NULL | `always-c-ptr` |
| a data buffer that callers may hold as a device pointer, like one result per batch entry | `devptr` |
| a function that must get no Fortran array forms at all | `fortran-arrays = false` |

## The values

Each value below comes with a table from a shipped file and the Fortran it produces.
The values `buffer`, `2d`, `3d` and `fortran-arrays = false` are not used by any shipped file today.
Their examples were generated from a scratch copy.

### `scalar-host`

One value that the host reads or writes.
The function gets a `_typed` form that takes it as a Fortran variable, and the array forms take it the same way.

```c
hipError_t hipOccupancyAvailableDynamicSMemPerBlock(size_t* dynamicSmemSize, const void* f,
                                                    int numBlocks, int blockSize);
```

```toml
[hipOccupancyAvailableDynamicSMemPerBlock]
dynamicSmemSize = "scalar-host"
f = "function-pointer"
```

```fortran
function hipOccupancyAvailableDynamicSMemPerBlock_typed(dynamicSmemSize,f,numBlocks,blockSize)
  ...
  integer(c_size_t),target :: dynamicSmemSize
  type(c_funptr), value :: f
```

### `scalar-device`

One value that a kernel writes in device memory, like the `devInfo` of hipSOLVER.
There is no `_typed` form, because a host variable would be wrong.
The array forms take a variable that lives on the device, and their `_devptr` twins take a `type(c_ptr)`.
It is not allowed in a routine with a batch count (see [Checking](@ref)).

```c
hipsolverStatus_t hipsolverDnDgesvdj(hipsolverDnHandle_t handle, hipsolverEigMode_t jobz, int econ,
                                     int m, int n, double* A, int lda, double* S, double* U, int ldu,
                                     double* V, int ldv, double* work, int lwork, int* devInfo,
                                     hipsolverGesvdjInfo_t params);
```

```toml
["hipsolverDn{S,D,C,Z}gesvdj"]
devInfo = "scalar-device"
```

```fortran
function hipsolverDnDgesvdj_rank_1(...)
  ...
  integer(c_int),target :: devInfo
  ...
function hipsolverDnDgesvdj_rank_1_devptr(...)
  ...
  type(c_ptr),value :: devInfo
```

### `scalar-pointer-mode`

One value in host or device memory, as the pointer mode of the handle says (`rocblas_set_pointer_mode`).
The `_typed` and array forms take a Fortran variable for host pointer mode.
The `_devptr` twins take a `type(c_ptr)` for device pointer mode.

```c
rocblas_status rocblas_ddot(rocblas_handle handle, rocblas_int n, const double* x, rocblas_int incx,
                            const double* y, rocblas_int incy, double* result);
```

```toml
["rocblas_{s,d,h,bf}dot"]
result = "scalar-pointer-mode"
```

```fortran
function rocblas_ddot_rank_1(handle,n,x,incx,y,incy,myResult)
  ...
  real(c_double),target,dimension(:) :: x
  real(c_double),target :: myResult
  ...
function rocblas_ddot_rank_1_devptr(handle,n,x,incx,y,incy,myResult)
  ...
  real(c_double),target,dimension(:) :: x
  type(c_ptr),value :: myResult
```

### `buffer`

A data buffer that a default would take for one value.
The scratch example below turns the `size_t` output of a size query, which a default makes `scalar-host`, back into an array.

```toml
[rocsparse_csritilu0_buffer_size]
buffer_size = "buffer"
```

```fortran
function rocsparse_csritilu0_buffer_size_rank_1(...)
  ...
  integer(c_size_t),target,dimension(:) :: buffer_size
```

### `struct-array`

A pointer to a C struct is one element by default.
This value makes it an array of structs.

```c
fftw_plan fftw_plan_guru64_dft(int rank, const fftw_iodim64* dims, int howmany_rank,
                               const fftw_iodim64* howmany_dims, ...);
```

```toml
[fftw_plan_guru64_dft]
dims = "struct-array"
```

```fortran
type(fftw_iodim64) :: dims(*)
```

### `handle-array`

A pointer to an opaque handle is one handle by default, often an output.
This value makes it an array of handles.
With `nullable` too, callers may leave it out, and the module procedure passes NULL.

```c
hipError_t hipDrvGraphAddMemcpyNode(hipGraphNode_t* phGraphNode, hipGraph_t hGraph,
                                    const hipGraphNode_t* dependencies, size_t numDependencies,
                                    const HIP_MEMCPY3D* copyParams, hipCtx_t ctx);
```

```toml
[hipDrvGraphAddMemcpyNode]
dependencies = ["handle-array", "nullable"]
```

```fortran
function hipDrvGraphAddMemcpyNode_opt(phGraphNode,hGraph,dependencies,numDependencies, &
    copyParams,ctx)
  ...
  type(c_ptr),optional,target :: dependencies(*)
  ...
  dependencies__p = c_null_ptr
  if (present(dependencies)) dependencies__p = c_loc(dependencies(1))
```

### `function-pointer`

A function declared `void*`, usually a kernel.
It becomes `type(c_funptr), value`, so callers pass `c_funloc(kernel)`.
See the `f` argument in the `scalar-host` example above.

### `by-value`

A pointer that C must receive by value.
Without it, `void** extra` of the launch functions is passed by reference, so a variable that holds `c_null_ptr` arrives as its own address, not as NULL.
HIP then sees both `kernelParams` and `extra` set and returns `hipErrorInvalidValue`.

```c
hipError_t hipModuleLaunchKernel(hipFunction_t f, unsigned int gridDimX, ..., hipStream_t stream,
                                 void** kernelParams, void** extra);
```

```toml
[hipModuleLaunchKernel]
extra = "by-value"
```

```fortran
type(c_ptr), value :: extra
```

### `by-reference`

An array of pointers written `T* x[]` is passed by value by default, so the caller passes a `c_ptr` to the array.
This value keeps it by reference, so a caller can pass one `type(c_ptr)` variable.

```c
rocfft_status rocfft_execute(const rocfft_plan plan, void* in_buffer[], void* out_buffer[],
                             rocfft_execution_info info);
```

```toml
[rocfft_execute]
in_buffer = "by-reference"
out_buffer = "by-reference"
```

```fortran
function rocfft_execute_(plan,in_buffer,out_buffer,myInfo) bind(c, name="rocfft_execute")
  ...
  type(c_ptr) :: in_buffer
  type(c_ptr) :: out_buffer
```

### `1d`, `2d` and `3d`

The rank of a data buffer in the array forms, in place of its natural rank (see [Defaults from the C declaration](@ref)).
In `rocblas_?rotg_strided_batched`, a batch stride follows `a`, `b`, `c` and `s`, which would make them matrices in `_strided_rank`.
They are one value per batch entry, so they stay vectors.

```toml
["rocblas_{s,d,c,z}rotg_strided_batched"]
a = "1d"
b = "1d"
c = "1d"
s = "1d"
```

```fortran
function rocblas_drotg_strided_batched_rank_1(handle,a,stride_a,b,stride_b,c,stride_c,s, &
    stride_s,batch_count)
  ...
  real(c_double),target,dimension(:) :: a
```

The scratch example below gives the data of a 2-D transform rank 2.
`_full_rank` then takes it as a matrix.

```toml
[hipfftExecC2C]
idata = "2d"
odata = "2d"
```

```fortran
function hipfftExecC2C_full_rank(plan,idata,odata,direction)
  ...
  complex(c_float_complex),target,dimension(:,:) :: idata
  complex(c_float_complex),target,dimension(:,:) :: odata
```

### `any-rank`

The rank depends on the call, like the data of an FFT whose plan decides it.
The function gets the forms `_rank_0` to `_rank_3` and no `_full_rank`.

```toml
[hipfftExecC2C]
idata = "any-rank"
odata = "any-rank"
```

```fortran
module procedure &
  hipfftExecC2C_rank_0,&
  hipfftExecC2C_rank_1,&
  hipfftExecC2C_rank_2,&
  hipfftExecC2C_rank_3
...
complex(c_float_complex),target,dimension(:,:,:) :: idata
```

### `nullable`

The C function accepts NULL for this argument.
The module procedure takes it `optional` and passes `c_null_ptr` when it is absent.
Passing `c_null_ptr` by reference would not work, because C would receive the address of the variable.
`nullable` goes with a pointer to one value (`scalar-host`, `scalar-pointer-mode`), a pointer to one struct or handle, or a `struct-array` or `handle-array`.

```c
rocsparse_status rocsparse_spmv_clear_extra(rocsparse_handle handle, rocsparse_spmv_descr descr,
                                            rocsparse_error* p_error);
```

```toml
["rocsparse_{dnmat_copy_data,dnmat_transpose,dnvec_descr_create_scalar,spmat_scale,spmv_clear_extra,spmv_set_extra}"]
p_error = "nullable"
```

```fortran
function rocsparse_spmv_clear_extra_opt(handle,descr,p_error)
  ...
  type(c_ptr),optional,target :: p_error
  type(c_ptr) :: p_error__p
  !
  p_error__p = c_null_ptr
  if (present(p_error)) p_error__p = c_loc(p_error)
```

### `always-c-ptr`

A data buffer that stays `type(c_ptr)` in the array forms too, so a caller can pass `c_null_ptr` or a device pointer.
It is the workaround for a buffer that may be NULL, since `nullable` is not allowed on a buffer.

```c
hipblasStatus_t hipblasDgetrfBatched(hipblasHandle_t handle, const int n, double* const A[],
                                     const int lda, int* ipiv, int* info, const int batchCount);
```

```toml
["hipblas{S,D,C,Z}getrfBatched"]
ipiv = "always-c-ptr"
```

```fortran
function hipblasDgetrfBatched_rank_1(handle,n,A,lda,ipiv,myInfo,batchCount)
  ...
  type(c_ptr) :: ipiv
  integer(c_int),target,dimension(:) :: myInfo
```

### `devptr`

A data buffer that the `_devptr` twins take as `type(c_ptr)`, while the other array forms keep it as an array.
Use it for a buffer that callers may hold as a device pointer, like one result per batch entry in device pointer mode.

```toml
["rocblas_{s,d}dot_strided_batched"]
result = "devptr"
```

```fortran
function rocblas_ddot_strided_batched_rank_1(...)
  ...
  real(c_double),target,dimension(:) :: myResult
  ...
function rocblas_ddot_strided_batched_rank_1_devptr(...)
  ...
  type(c_ptr),value :: myResult
```

### `fortran-arrays = false`

A table key, not an argument value.
It withholds every array form of the function, so only the `bind(C)` form and the `_typed` form remain.
The scratch example below leaves `hipfftExecZ2Z` with its `bind(C)` form only.

```toml
[hipfftExecZ2Z]
fortran-arrays = false
```

```fortran
interface hipfftExecZ2Z
  function hipfftExecZ2Z_(plan,idata,odata,direction) bind(c, name="hipfftExecZ2Z")
    ...
  end function
end interface
```

## Combining values

An argument takes one value, or a list of values that answer different questions.

```toml
dependencies = ["handle-array", "nullable"]
```

These rules are checked when the file is loaded.

- At most one value says what the argument is (`scalar-host`, `scalar-device`, `scalar-pointer-mode`, `buffer`, `struct-array`, `handle-array`, `function-pointer`).
- At most one value says how it is passed (`by-value`, `by-reference`).
- At most one value gives its rank (`1d`, `2d`, `3d`, `any-rank`).
- A value appears once.
- `struct-array`, `handle-array`, `function-pointer`, `by-value`, `by-reference` and `any-rank` take no other value.
  The one exception is `struct-array` or `handle-array` with `nullable`.
- `always-c-ptr` does not go with a `scalar-*` value.
  The array forms of a scalar already have a `_devptr` twin that takes it as `type(c_ptr)`.
- A rank (`1d`, `2d`, `3d`) does not go with a `scalar-*` value nor with `always-c-ptr`.
- `devptr` does not go with a `scalar-*` value, `always-c-ptr` or `nullable`.
- `nullable` does not go with `scalar-device`, `buffer`, `always-c-ptr` or a rank.

## Table keys

### One table per C function

A table is named after a C function and its keys are the names of the arguments.

```toml
format = 1

[hipfftEstimate1d]
workSize = "scalar-host"
```

A table names the C function exactly.
The Fortran generic has the same name.

### Braces

A key with braces names several functions, as in a shell.
It must be quoted.

```toml
["rocsparse_{s,d,c,z}csritilu0_history"]
niter = "scalar-host"
```

An empty alternative is allowed, so `["x{,_64}"]` names `x` and `x_64`.
Nested braces and braces with one alternative are errors.
A function named by two keys is an error, even when both say the same thing.

### Variants

A variant with no table of its own takes the whole table of its base function.

- An `_spt` function (per-thread default stream) takes the table of the same name without `_spt`.
- An ILP64 `_64` function takes the table of the 32-bit function.
- A `_64_spt` function takes the table of the `_64` function, and when there is none, the table of the 32-bit function.

Nothing else is inherited.
A `_v2` is a new API, and an `_ex` function does not inherit from the function without `_ex` either.
Give it a table of its own, or add it to the base key with braces.

```text
$ ./gen.sh --explain rocblas_ddot_64
rocblas_ddot_64: .../src/rocblas/metadata/rocblas.toml
  ["rocblas_{s,d,h,bf}dot"] (inherited from rocblas_ddot)
    result = "scalar-pointer-mode"
  C signature (/opt/rocm/include/rocblas/rocblas.h): no default applies
```

A variant that has its own table does not merge it with the base table.
Its table replaces the base table entirely, so every key it leaves out is lost for that variant.
The generator warns when that happens.
This message comes from adding a table `[rocblas_srot_64]` with `c` only, while the base table names `c` and `s`.

```text
┌ Warning: rocblas.toml: 1 variant table(s) replace their base's and drop some of its keys (repeat them, or name both with braces, x{,_64}):
│   masked =
│    1-element Vector{String}:
│     "[rocblas_srot_64] drops s of " ⋯ 28 bytes ⋯ ",_batched,_strided_batched}]"
```

To fix it, repeat the missing keys in the variant table, or name both functions with one key such as `["rocblas_srot{,_64}"]`.

### Argument names

Name each argument as the C header spells it.
The module renames some arguments that clash with Fortran keywords or intrinsics, like `info` to `myInfo`, `data` to `myData` and `result` to `myResult`.
The module spelling is accepted but reported.

```text
┌ Warning: rocsparse.toml: 1 argument(s) named as the module spells them, not as the C header does:
│   emitted =
│    1-element Vector{String}:
│     "[rocsparse_{s,d,c,z}csritilu0_history] myData (the C name is data)"
```

## Checking

The generator checks the metadata at three moments.
A malformed file stops the run when it is loaded.
An entry that does not fit the parsed C function is a warning, or an error with `ROCM_FORTRAN_STRICT=1`.
A name that matches nothing is always a warning.
The messages below are real, provoked on copies of `rocsparse.toml`, `rocsolver.toml`, `rocblas.toml` and `rocrand.toml`.
The troubleshooting steps are in [Troubleshooting](@ref).

### Errors when the file is loaded

The run stops and the library is not generated.
Each message starts with the file name and the key as the file writes it.

| Mistake | Message |
|---|---|
| `format` missing or wrong | ``rocsparse.toml: `format = 1` is required, found 2`` |
| a value that does not exist | `rocsparse.toml: ["rocsparse_{s,d,c,z}csritilu0_history"] niter = "scalar": the values are scalar-host, scalar-device, ...` |
| a value that is not a string or a list | `rocsparse.toml: ["rocsparse_{s,d,c,z}csritilu0_history"] niter: not a string or list` |
| two values that do not combine | `rocsparse.toml: ["rocsparse_{s,d,c,z}csritilu0_history"] niter = ["scalar-host", "1d"]: a rank applies to a data buffer in the array forms` |
| `nullable` on a buffer | `rocsparse.toml: ["rocsparse_{s,d,c,z}csritilu0_history"] data = ["buffer", "nullable"]: nullable applies to a pointer to one value (scalar-host, scalar-pointer-mode) or to one struct` |
| a function named by two keys | ``rocsparse.toml: `rocsparse_dcsritilu0_history` has two tables, ["rocsparse_{s,d,c,z}csritilu0_history"] and [rocsparse_dcsritilu0_history]`` |
| unbalanced braces | `rocsparse.toml: ["rocsparse_{s,d csritilu0_history"]: ArgumentError: unbalanced braces` |
| `fortran-arrays = true` | ``rocsparse.toml: ["rocsparse_{s,d,c,z}csritilu0_history"] fortran-arrays: only `false` is meaningful, not true`` |

In the log, the message follows `ERROR: LoadError:` and a Julia stack trace, then the run summary.

```text
ERROR: LoadError: rocsparse.toml: ["rocsparse_{s,d,c,z}csritilu0_history"] niter = "scalar": the values are scalar-host, scalar-device, scalar-pointer-mode, buffer, struct-array, handle-array, function-pointer, by-value, by-reference, 1d, 2d, 3d, any-rank, nullable, always-c-ptr, devptr
...
┌ Error: Failed to generate rocsparse: exit code 1
...
┌ Error: 1 library/libraries FAILED to generate; their previous output in ... is STALE
```

### Entries that do not fit the C function

These checks need the parsed headers, so a header change can trigger them.
By default the run warns, ignores the entry and goes on, so the argument binds as its C declaration says.
With `ROCM_FORTRAN_STRICT=1` the run stops instead.

A value that does not apply to its C argument.

```text
┌ Warning: rocsparse.toml: 8 value(s) that do not apply to the C argument (a header that changed, or a variant that inherits a table): their entries are ignored, so these arguments bind as their C declaration says; fix or remove them: rocsparse_scsritilu0_history data = "nullable" (not a pointer to one value or struct), rocsparse_scsritilu0_history buffer_size = "scalar-host" (not a pointer to a value), ...
```

A `scalar-device` value in a routine with a batch count.
There the kernel writes one value per batch entry, so the argument is an array.
Remove the entry, or use `devptr`.

```text
┌ Warning: rocsolver.toml: scalar-device in a batched routine, where a kernel-written value is one per batch entry, an array; the entries are ignored, so they bind as buffers (fix them: no entry, or devptr): rocsolver_dgetrf_batched myInfo, rocsolver_dgetrf_batched_64 myInfo
```

A struct passed or returned by value that the module does not define.
No Fortran type matches its layout, so the functions are left out.
Add the struct to `keep_structs` in `src/<lib>/<lib>.toml` (see [Adding a library](@ref)).

```text
┌ Warning: struct passed or returned by value but not emitted, so no Fortran type matches its ABI; the functions are left out (emit the struct with keep_structs): rocrand_set_seed_uint4(seed)
```

With `ROCM_FORTRAN_STRICT=1`, the same messages stop the run.

```text
ERROR: LoadError: ROCM_FORTRAN_STRICT: rocsparse.toml: 8 value(s) that do not apply to the C argument ...
```

### Names that match nothing

A table whose functions the headers do not declare, or an argument the function does not have, is never applied.
The run warns and goes on, even with `ROCM_FORTRAN_STRICT=1`.
The cause is a typo, an API that was removed, or an API newer than the headers.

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

### Other warnings

An entry that only repeats a default.

```text
┌ Warning: rocsparse.toml: 1 entry only repeats the default from the C signature; remove them:
│   sort!(collect(repeated)) =
│    1-element Vector{String}:
│     "[rocsparse_csritilu0_buffer_s" ⋯ 18 bytes ⋯ "size query: a size_t output)"
```

`--explain` prints the same finding in full.

```text
$ ./gen.sh --explain rocsparse_csritilu0_buffer_size
rocsparse_csritilu0_buffer_size: .../src/rocsparse/metadata/rocsparse.toml
  [rocsparse_csritilu0_buffer_size]
    buffer_size = "scalar-host"
  C signature (/opt/rocm/include/rocsparse/rocsparse.h):
    buffer_size: the table only repeats the default "scalar-host" (size query: a size_t output); remove it
```

An argument whose documentation in the header disagrees with the binding.
The generator reads the `@param` text of each typed pointer.
When it clearly says one value on the host, on the device, in either memory, or an array, and the binding differs, the run warns.
This check never changes a binding, because the documentation is prose and may be wrong.
Header bugs that would trigger it are listed in `DOC_ERRATA` in `src/common/doc_check.jl`.

```text
┌ Warning: rocsolver.toml: 1 argument(s) whose doc comment disagrees with the binding (a metadata entry to add or fix, or prose to ignore):
│ ["rocsolver_{s,d}syevj"] n_sweeps: doc says scalar-device, binding has buffer ("pointer to a rocblas_int on the GPU.")
```

An info line lists the functions with an argument named `alpha`, `beta`, `alphai` or `betai` that is still an array and that no table names.
Such an argument is almost always one value, so check these functions.
