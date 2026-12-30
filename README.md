# rocm-fortran-generator

Generates the Fortran bindings of the HIP runtime, ROCTx, RCCL and the ROCm math libraries from their C headers.
It reads the headers with [Clang.jl](https://github.com/JuliaInterop/Clang.jl) and writes one Fortran module per library.
The generated modules are committed in the `bindings/fortran/` tree of
[rocm-systems](https://github.com/ROCm/rocm-systems) and [rocm-libraries](https://github.com/ROCm/rocm-libraries).
This repository holds only the generator. It is a tool for the maintainers of the bindings and is not shipped in ROCm.

The documentation is at https://rocm.github.io/rocm-fortran-generator/.

## Quick start

On Linux, install Julia 1.11, 1.12 or 1.13 and ROCm in `/opt/rocm`, then run these two commands.

```bash
./gen.sh roctx rocfft        # generate two modules into fortran/
bash check_mods.sh           # compile them
```

`./gen.sh` alone generates all 15 libraries. The first run installs the Julia dependencies.
Every script prints its options with `-h`.
The [documentation](https://rocm.github.io/rocm-fortran-generator/) covers checkouts, fixing a binding and adding a library.

## Contributing

See [`CONTRIBUTING.md`](CONTRIBUTING.md). To report a vulnerability, see [`SECURITY.md`](SECURITY.md).

## License

MIT, see [`LICENSE`](LICENSE).
