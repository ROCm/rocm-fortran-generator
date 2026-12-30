# Project

This page is for anyone who wants to know how the project is versioned, how to contribute, and who maintains it.

## Versioning

The version is the `version` field of `src/Project.toml`.
It is `1.0.0` today.
Every run prints it on its first line and writes it to `.provenance`, with the commit of the generator.

```
[ Info: rocm-fortran-generator 1.0.0
```

The version follows semantic versioning.
A change to the generated Fortran that breaks existing programs needs a new major version.

No release has been tagged yet.
The repository on GitHub has no tag, so every `.provenance` says `1.0.0` whatever the commit.
Use the commit in `.provenance` to know which generator made a module.
Releases will be tagged `vX.Y.Z`.
The documentation workflow already publishes the site for tags that start with `v`.

## Contributing

Read [`CONTRIBUTING.md`](https://github.com/ROCm/rocm-fortran-generator/blob/main/CONTRIBUTING.md) before you open a pull request.
The main steps follow.

1. Report a wrong or missing binding as a GitHub issue.
   Give the C declaration, the Fortran you expected and the ROCm version.
   Attach `fortran/.provenance` if you generated the module yourself.
2. External contributors open the pull request from a fork.
   AMD employees open it from a branch `users/<github-user>/<topic>` of this repository.
3. Run the unit tests before you submit.
   A change to the generated output should also pass the local [Checks](@ref).
4. A code owner from `@ROCm/rocm-fortran-maintainers` must approve the pull request before it is merged.

Most binding fixes change one line of a metadata file (see [Fixing a binding](@ref)).
To report a vulnerability, follow [`SECURITY.md`](https://github.com/ROCm/rocm-fortran-generator/blob/main/SECURITY.md) instead of opening an issue.

## Maintainers

| Role | Contact |
| --- | --- |
| Maintainer | Alexis Montoison ([@amontoison](https://github.com/amontoison)) |
| Product owner | Saad Rahim ([@saadrahim](https://github.com/saadrahim)) |

Pull requests are reviewed by [@ROCm/rocm-fortran-maintainers](https://github.com/orgs/ROCm/teams/rocm-fortran-maintainers), the code owners of the whole repository.

## License

The generator is released under the MIT license.
See [`LICENSE`](https://github.com/ROCm/rocm-fortran-generator/blob/main/LICENSE).
The modules it writes carry the same MIT header.

## Acknowledgement

The generator was inspired by the Julia bindings that [AMDGPU.jl](https://github.com/JuliaGPU/AMDGPU.jl) generates with Clang.jl.
It uses the same parser, [Clang.jl](https://github.com/JuliaInterop/Clang.jl), as a dependency.
The code that turns the parsed declarations into Fortran was written for this project.
