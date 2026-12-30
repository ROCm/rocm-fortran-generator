# Builds the documentation site with julia --project=docs docs/make.jl.
# In CI, deploydocs pushes docs/build to the gh-pages branch.
using Documenter
using TOML

# The generator's version, from src/Project.toml.
const VERSION_STRING = TOML.parsefile(joinpath(@__DIR__, "..", "src", "Project.toml"))["version"]

makedocs(
  sitename = "rocm-fortran-generator",
  repo = Remotes.GitHub("ROCm", "rocm-fortran-generator"),
  format = Documenter.HTML(
    prettyurls = get(ENV, "CI", nothing) == "true",
    canonical = "https://rocm.github.io/rocm-fortran-generator",
    edit_link = "main",
    inventory_version = VERSION_STRING,
  ),
  pages = [
    "Home" => "index.md",
    "Getting started" => "getting-started.md",
    "What the generator produces" => "generated-modules.md",
    "Regenerating" => "regenerating.md",
    "Fixing a binding" => "fixing-a-binding.md",
    "The metadata file" => "metadata.md",
    "Adding a library" => "adding-a-library.md",
    "Checks" => "checks.md",
    "Internals" => "internals.md",
    "Troubleshooting" => "troubleshooting.md",
    "Project" => "project.md",
  ],
  # DOCS_LINKCHECK=1 also checks the external links (needs the network).
  linkcheck = get(ENV, "DOCS_LINKCHECK", "") == "1",
  warnonly = false,
)

deploydocs(
  repo = "github.com/ROCm/rocm-fortran-generator.git",
  devbranch = "main",
  push_preview = false,
)
