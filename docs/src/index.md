# rocm-fortran-generator

This site is for the people who keep the Fortran bindings of ROCm up to date.
It explains how to regenerate them, how to fix a wrong one and how to add a library.

## What it is

The generator reads the C headers of a ROCm library and writes one Fortran module for it.
The module holds the `bind(c)` interfaces, the enum constants and the derived types.
When the library returns a status, it also holds an error-check routine such as `rocfftCheck`.
It also holds overloads that take Fortran arrays and scalars instead of C pointers.

Here is one C function from `rocfft/rocfft.h` and what the generator makes of it.

```c
ROCFFT_EXPORT rocfft_status rocfft_plan_get_work_buffer_size(const rocfft_plan plan,
                                                             size_t*           size_in_bytes);
```

```fortran
  interface rocfft_plan_get_work_buffer_size
    function rocfft_plan_get_work_buffer_size_(plan,size_in_bytes) &
        bind(c, name="rocfft_plan_get_work_buffer_size")
      import
      implicit none
      integer(c_int) :: rocfft_plan_get_work_buffer_size_
      type(c_ptr),value :: plan
      type(c_ptr),value :: size_in_bytes
    end function

    module procedure rocfft_plan_get_work_buffer_size_typed
  end interface
...
    function rocfft_plan_get_work_buffer_size_typed(plan,size_in_bytes)
      implicit none
      integer(kind(rocfft_status_success)) :: rocfft_plan_get_work_buffer_size_typed
      type(c_ptr), value :: plan
      integer(c_size_t),target :: size_in_bytes
...
```

A Fortran program calls `rocfft_plan_get_work_buffer_size(plan, n)` with an `integer(c_size_t)` variable `n`.
It does not need `c_loc`.

The generator is written in Julia and parses the headers with [Clang.jl](https://github.com/JuliaInterop/Clang.jl).
You do not need to know Julia to run it or to fix a binding.

## What it is not

- It is not a library. Nothing in this repository is linked into a Fortran program.
- It is not shipped in ROCm. It is a tool for the maintainers of the bindings.
- It does not hold the bindings. The generated modules are committed in the `bindings/fortran/` tree of
  [rocm-systems](https://github.com/ROCm/rocm-systems) and [rocm-libraries](https://github.com/ROCm/rocm-libraries).
- It does not run the bindings on a GPU. It writes the modules and checks that they compile.

## Start here

| You want to | Read |
|---|---|
| Generate the bindings for the first time | [Getting started](@ref) |
| Regenerate a binding after a header changed | [Regenerating](@ref) |
| Fix a binding that is wrong | [Fixing a binding](@ref), then [The metadata file](@ref) |
| Add a ROCm library | [Adding a library](@ref) |
| Work on the generator itself | [Internals](@ref) and [Checks](@ref) |

## Supported libraries

The generator knows 15 libraries.
The name in the first column is the one you pass to `gen.sh`. It is also the Fortran module name, as in `use rocfft`.
The header is relative to the include directory of an installed ROCm, such as `/opt/rocm/include`.
The last column is the monorepo that commits the module, and the directory in it.

| Name | Library | Header | Committed in |
|---|---|---|---|
| `hip` | HIP runtime | `hip/hip_runtime_api.h` | rocm-systems, `bindings/fortran/hip/` |
| `roctx` | ROCTx | `rocprofiler-sdk-roctx/roctx.h` | rocm-systems, `bindings/fortran/roctx/` |
| `rccl` | RCCL | `rccl/rccl.h` | rocm-systems, `bindings/fortran/rccl/` |
| `rocblas` | rocBLAS | `rocblas/rocblas.h` | rocm-libraries, `bindings/fortran/rocblas/` |
| `hipblas` | hipBLAS | `hipblas/hipblas.h` | rocm-libraries, `bindings/fortran/hipblas/` |
| `rocsolver` | rocSOLVER | `rocsolver/rocsolver.h` | rocm-libraries, `bindings/fortran/rocsolver/` |
| `hipsolver` | hipSOLVER | `hipsolver/hipsolver.h` | rocm-libraries, `bindings/fortran/hipsolver/` |
| `rocsparse` | rocSPARSE | `rocsparse/rocsparse.h` | rocm-libraries, `bindings/fortran/rocsparse/` |
| `hipsparse` | hipSPARSE | `hipsparse/hipsparse.h` | rocm-libraries, `bindings/fortran/hipsparse/` |
| `rocfft` | rocFFT | `rocfft/rocfft.h` | rocm-libraries, `bindings/fortran/rocfft/` |
| `hipfft` | hipFFT | `hipfft/hipfft.h` | rocm-libraries, `bindings/fortran/hipfft/` |
| `hipfftxt` | hipFFT Xt and Mp (`hipfftXt*`, `hipfftMp*`) | `hipfft/hipfftMp.h` | rocm-libraries, `bindings/fortran/hipfft/` |
| `hipfftw` | hipFFTW | `hipfft/hipfftw.h` | rocm-libraries, `bindings/fortran/hipfft/` |
| `rocrand` | rocRAND | `rocrand/rocrand.h` | rocm-libraries, `bindings/fortran/rocrand/` |
| `hiprand` | hipRAND | `hiprand/hiprand.h` | rocm-libraries, `bindings/fortran/hiprand/` |

The `hipfftxt` module uses the `hipfft` module and re-exports it.
The three hipFFT modules share one directory because they come from one project.

## Status

The generator is in active development and maintained by AMD.
[Project](@ref) lists the maintainers and the license.
The CI of rocm-systems and rocm-libraries runs it on every pull request that changes a header and once a day (see [How the monorepo CI uses the generator](@ref)).
Nobody edits the bindings by hand.
The outputs on this site come from ROCm 10.3 installed in `/opt/rocm`, and from checkouts of the two monorepos.
