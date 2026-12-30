# Fixing a binding

This page is for anyone who finds a Fortran binding that does not match its C function and wants to fix it.
The generated `.F90` files are never edited by hand.
You fix the generator input, most often one entry in the library's metadata file, and regenerate.

The commands and outputs below come from real runs against the ROCm 10.3 headers in `/opt/rocm/include`.
Long outputs are trimmed with `...`.

## A worked example

[ROCm/hipfort#691](https://github.com/ROCm/hipfort/issues/691) reports that `niter` of `rocsparse_?csritilu0_history` is one value but is bound as an array.
This section fixes it from start to end.

### The C function

`rocsparse_dcsritilu0_history` is declared in `rocsparse/internal/precond/rocsparse_csritilu0.h`.

```c
rocsparse_status rocsparse_dcsritilu0_history(rocsparse_handle     handle,
                                              rocsparse_itilu0_alg alg,
                                              rocsparse_int*       niter,
                                              double*              data,
                                              size_t               buffer_size,
                                              void*                buffer);
```

Its documentation says what the two pointers are.

```text
*  @param[out]
*  niter       number of performed iterations.
*  @param[out]
*  data        norms.
```

The example in the header passes `&history_niter`, the address of one host integer, and `history.data()`, a host array.
So `niter` is one value written on the host and `data` is an array.
The C type `rocsparse_int*` cannot tell the two apart, so the generator treats both pointers as data buffers.

### The binding before the fix

Generate rocSPARSE alone.

```shell
./gen.sh rocsparse
```

The generic `rocsparse_dcsritilu0_history` gets these Fortran array forms (`USE_ASSUMED_SHAPE`).

```fortran
function rocsparse_dcsritilu0_history_rank_0(handle,alg,niter,myData,buffer_size,buffer)
  ...
  integer(c_int),target :: niter
  real(c_double),target :: myData
  ...
function rocsparse_dcsritilu0_history_rank_1(handle,alg,niter,myData,buffer_size,buffer)
  ...
  integer(c_int),target,dimension(:) :: niter
  real(c_double),target,dimension(:) :: myData
```

Every buffer has the same rank in a form.
So no form takes one integer `niter` and an array `data`, which is the natural call.

```fortran
program history
  use iso_c_binding
  use rocsparse
  implicit none
  type(c_ptr) :: handle, buffer
  integer(c_size_t) :: buffer_size
  integer(c_int) :: niter
  real(c_double) :: hist(1000)
  integer :: stat
  stat = rocsparse_dcsritilu0_history(handle, rocsparse_itilu0_alg_default, &
                                      niter, hist, buffer_size, buffer)
end program
```

gfortran rejects it in the F2008 tier.

```text
$ gfortran -std=f2008 -cpp -DUSE_ASSUMED_SHAPE -c fortran/rocm-libraries/rocsparse/rocsparse.F90
$ gfortran -std=f2008 -fsyntax-only history.f90
history.f90:10:9:

   10 |   stat = rocsparse_dcsritilu0_history(handle, rocsparse_itilu0_alg_default, &
      |         1
Error: There is no specific function for the generic ‘rocsparse_dcsritilu0_history’ at (1)
```

The F2018 tier (`USE_ASSUMED_RANK`) accepts the call, because an assumed-rank dummy takes an argument of any rank.
It still passes `niter` through a `dimension(..)` dummy, and the module has no `_typed` form for it.

### What applies to the function

`--explain` prints the metadata table that applies to a C function, then what the generator derives from its C signature.

```text
$ ./gen.sh --explain rocsparse_dcsritilu0_history
rocsparse_dcsritilu0_history: .../src/rocsparse/metadata/rocsparse.toml
  no table: the C declaration alone
  C signature (/opt/rocm/include/rocsparse/rocsparse.h): no default applies
```

There is no table and no default, so `niter` binds as its C type says, as a data buffer.

### The metadata entry

`niter` is one value written on the host, so its value is `scalar-host` (see [Choosing a value](@ref)).
Add one table to `src/rocsparse/metadata/rocsparse.toml`.
The braces name the four precisions at once.

```toml
["rocsparse_{s,d,c,z}csritilu0_history"]
niter = "scalar-host"
```

`--explain` now shows it.

```text
$ ./gen.sh --explain rocsparse_dcsritilu0_history
rocsparse_dcsritilu0_history: .../src/rocsparse/metadata/rocsparse.toml
  ["rocsparse_{s,d,c,z}csritilu0_history"]
    niter = "scalar-host"
  C signature (/opt/rocm/include/rocsparse/rocsparse.h): no default applies
```

### The binding after the fix

Regenerate with `ROCM_FORTRAN_STRICT=1`, which stops the run if an entry does not apply to its C argument.

```shell
ROCM_FORTRAN_STRICT=1 ./gen.sh rocsparse
```

The run prints no warning.
The generic gains a `_typed` form, and the array forms take `niter` as one integer.

```fortran
function rocsparse_dcsritilu0_history_typed(handle,alg,niter,myData,buffer_size,buffer)
  ...
  integer(c_int),target :: niter
  type(c_ptr) :: myData
  ...
function rocsparse_dcsritilu0_history_rank_1(handle,alg,niter,myData,buffer_size,buffer)
  ...
  integer(c_int),target :: niter
  real(c_double),target,dimension(:) :: myData
```

The program above now compiles in both array tiers.

```text
$ gfortran -std=f2008 -cpp -DUSE_ASSUMED_SHAPE -c fortran/rocm-libraries/rocsparse/rocsparse.F90
$ gfortran -std=f2008 -fsyntax-only history.f90
$ gfortran -std=f2018 -cpp -DUSE_ASSUMED_RANK -c fortran/rocm-libraries/rocsparse/rocsparse.F90
$ gfortran -std=f2018 -fsyntax-only history.f90
```

Finish with `bash check_mods.sh`, which compiles every generated module in the three tiers.

## The procedure

1. Regenerate the library and read the warnings.

   ```shell
   ./gen.sh rocsolver
   ```

   Set `ROCM_LIBRARIES` or `ROCM_SYSTEMS` to generate from a checkout (see [Regenerating](@ref)).
   Many wrong bindings are already reported.
   For example, rocSOLVER reports this when its entry for `n_sweeps` is removed.

   ```text
   ┌ Warning: rocsolver.toml: 1 argument(s) whose doc comment disagrees with the binding (a metadata entry to add or fix, or prose to ignore):
   │ ["rocsolver_{s,d}syevj"] n_sweeps: doc says scalar-device, binding has buffer ("pointer to a rocblas_int on the GPU.")
   ```

   The warning names the table to edit as the file writes it.
   [Checking](@ref) lists every message.
2. Run `./gen.sh --explain <c-function>` to see the table that applies and the defaults the C signature gives.
   An argument that appears in neither part binds as its C type says.
3. Read the documentation of the argument in the C header.
   Decide whether it is one value or an array, and in which memory it lives (host, device, or either as the handle's pointer mode says).
   [Choosing a value](@ref) maps each answer to a value.
4. Edit the table in `src/<lib>/metadata/<lib>.toml`.
   When the run reads a checkout that has its own `metadata/` directory, edit that file instead (see [Where the file is](@ref)).
   - Name the argument as the C header does, `info` and not the module's `myInfo`.
   - When a key already names the function, add the entry to that table. A function named by two keys is an error.
   - To change only some of the functions a brace key names, split the key.
   - Write only what the defaults get wrong. An entry that repeats a default is reported.
5. Regenerate with `ROCM_FORTRAN_STRICT=1`.
   Check that the warning is gone and that `--explain` shows the entry.
6. Compile a call that uses the fixed form, then run `bash check_mods.sh` and the tests in [Checks](@ref).

When the problem is not about one function but about a rule many functions share, the fix belongs in the generator code (`src/common/`) with a unit test in `src/test/runtests.jl`.
See [Internals](@ref).

Some problems have no metadata fix today.
A data buffer cannot be made optional, because `nullable` is rejected on a buffer.
The workaround is `always-c-ptr`, which keeps the argument as `type(c_ptr)` in every form so a caller can pass `c_null_ptr`.

## What the generator decides on its own

The metadata only says what the C declaration cannot.
Everything else follows from the C types, the function name and the argument positions.

### The forms of a generic

For every C function `X`, the module has a generic `X` with some of these forms.
[What the generator produces](@ref) shows each of them with real code.

| Form | What it takes | When it exists |
|---|---|---|
| `X_` (`bind(C)`) | every pointer as `type(c_ptr)`, exactly the C signature | always, but out of the generic when `X_opt` replaces it |
| `X_typed` | each scalar the metadata names as a Fortran variable (`real :: alpha`), the other pointers as `type(c_ptr)` | the function has a `scalar-host` or `scalar-pointer-mode` argument, or a `const char*` input in a library with `string_args` |
| `X_devptr` | the pointer-mode scalars as `type(c_ptr)` and the host-only scalars still typed | the function has both kinds |
| `X_opt` | a `nullable` argument as `optional` | the function has such an argument that is not a scalar |
| `X_rank_0`, `X_rank_1`, `X_full_rank`, `X_strided_rank` (F2008) and `X_assumed_rank` (F2018) | each data buffer as a Fortran array and the scalars typed | the function has a data buffer |
| `_devptr` twins of the array forms | the same arrays, with the pointer-mode scalars, the `scalar-device` scalars and the `devptr` buffers as `type(c_ptr)` | the function has one of those, and the twin still keeps a Fortran array |

The array forms exist only in the F2008 tier (`USE_ASSUMED_SHAPE`) and the F2018 tier (`USE_ASSUMED_RANK`).
`_rank_0` and `_rank_1` take every buffer as a scalar or as a vector.
`_full_rank` takes each buffer at its natural rank.
`_strided_rank` takes the buffers of a strided-batched routine with the batch as one more dimension.

### Defaults from the C declaration

- A typed pointer (`float*`) is a data buffer, an array in the array forms.
  A pointer to a C struct is one element.
  A pointer named like a workspace (`work`, `workspace`, `buffer`, `pBuffer`, `externalBuffer`, `temp_buffer`, `scratch`, with an optional `d_` prefix) stays `type(c_ptr)`.
- The natural rank of a buffer is 1.
  It is 2 in `_full_rank` when a leading dimension (`lda`, ...) follows it, so the `A` of `gemv` is a matrix.
  It gains one more in `_strided_rank` when a batch stride (`stride_A`, `stridex`, ...) follows the buffer, its leading dimension or its increment.
- An array of pointers written with an explicit `*` (`T* x[]`, `T* const* x`, the `A` of a batched routine) is passed by value, so the caller passes a `c_ptr` to the array.
  A plain `T**` is an output (the pointer of `hipMalloc`, a created handle) and stays by reference.
  So does an array of a pointer typedef (`const hipGraphNode_t*`), which is an array of handles.

### Defaults from the function name and the argument position

These rules make some pointers one value.
`--explain` prints the rule it applied after `default`.

- In a size query (a name with `_buffer_size` or `bufferSize`), the last integer output and every `size_t` output are `scalar-host` (`lwork`, `buffer_size`).
- In a getter (a name with `_get_` or `Get`) that has no integer passed by value, the integer and enum outputs are `scalar-host` (`rows`, `idx_base`).
  An integer passed by value would be an index, so the outputs could be arrays.
- In a library with `[library] solver_info_handles`, in a routine whose first argument is such a handle, the last argument is the `info` the kernel writes when it is an integer output.
  In a batched routine it is the argument before the batch count.
  It is `scalar-device`, or a buffer with `devptr` when the routine has a batch count (one `info` per batch entry).
- In a library with `[library] pointer_mode = true`, a `const` pointer named `alpha` or `beta` is `scalar-pointer-mode`.

```text
$ ./gen.sh --explain rocsolver_dgetrf rocsolver_dgetrf_batched hipblasSgemv
rocsolver_dgetrf: .../src/rocsolver/metadata/rocsolver.toml
  no table: the C declaration alone
  C signature (/opt/rocm/include/rocsolver/rocsolver.h):
    info = "scalar-device"   (default: solver: its last integer output, the info the kernel writes)

rocsolver_dgetrf_batched: .../src/rocsolver/metadata/rocsolver.toml
  no table: the C declaration alone
  C signature (/opt/rocm/include/rocsolver/rocsolver.h):
    info = "devptr"   (default: solver: its last integer output, one info per batch entry, a buffer)

hipblasSgemv: .../src/hipblas/metadata/hipblas.toml
  no table: the C declaration alone
  C signature (/opt/rocm/include/hipblas/hipblas.h):
    alpha = "scalar-pointer-mode"   (default: pointer mode: a const alpha or beta)
    beta = "scalar-pointer-mode"   (default: pointer mode: a const alpha or beta)
```

The metadata always has the last word.
An argument that a table names is taken as the table says, even where a default would decide otherwise.

### An example of the defaults at work

hipBLAS sets `pointer_mode = true`, so `alpha` and `beta` of `hipblasSgemv` are `scalar-pointer-mode` with no entry in the file.

```c
hipblasStatus_t hipblasSgemv(hipblasHandle_t handle, hipblasOperation_t trans, int m, int n,
                             const float* alpha, const float* AP, int lda, const float* x, int incx,
                             const float* beta, float* y, int incy);
```

`AP` is followed by `lda`, so `_full_rank` takes it as a matrix.
`_full_rank` takes `alpha` and `beta` as Fortran reals, and its `_devptr` twin takes them as device pointers.

```fortran
function hipblasSgemv_full_rank(handle,trans,m,n,alpha,AP,lda,x,incx,beta,y,incy)
  ...
  real(c_float),target :: alpha
  real(c_float),target,dimension(:,:) :: AP
  ...
function hipblasSgemv_full_rank_devptr(handle,trans,m,n,alpha,AP,lda,x,incx,beta,y,incy)
  ...
  type(c_ptr),value :: alpha
  real(c_float),target,dimension(:,:) :: AP
```

A program then calls the same generic in each pointer mode.

```fortran
real, pointer :: dA(:,:), dx(:), dy(:)
! host pointer mode, _full_rank
call hipblasCheck(hipblasSgemv(h, HIPBLAS_OP_N, m, n, 1.0, dA, lda, dx, 1, 0.0, dy, 1))
! device pointer mode, _full_rank_devptr
call hipblasCheck(hipblasSgemv(h, HIPBLAS_OP_N, m, n, d_alpha, dA, lda, dx, 1, d_beta, dy, 1))
! any mode, the bind(C) form
call hipblasCheck(hipblasSgemv(h, HIPBLAS_OP_N, m, n, c_loc(alpha), c_loc(dA), lda, &
                               c_loc(dx), 1, c_loc(beta), c_loc(dy), 1))
```

### Default values of derived types

Every component of a derived type has a default value, so a declared variable holds what `= {}` gives it in C.
That is zero, `.false.`, `c_null_ptr`, `c_null_funptr` or `c_null_char`.
A component of another derived type of the module defaults to `T()`, so a structure constructor can leave out any component.
The components of `dim3` default to 1.
When the headers define an initializer macro such as `NCCL_CONFIG_INITIALIZER`, Clang evaluates it and its values become the defaults.
So `type(ncclConfig_t) :: config` holds what `ncclConfig_t config = NCCL_CONFIG_INITIALIZER;` holds in C.
