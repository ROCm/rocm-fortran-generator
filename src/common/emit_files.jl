###############################################################################
# Copyright (C) 2026 Advanced Micro Devices, Inc. All rights reserved.
#
# SPDX-License-Identifier: MIT
#
# Permission is hereby granted, free of charge, to any person obtaining a copy
# of this software and associated documentation files (the "Software"), to deal
# in the Software without restriction, including without limitation the rights
# to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
# copies of the Software, and to permit persons to whom the Software is
# furnished to do so, subject to the following conditions:
#
# The above copyright notice and this permission notice shall be included in
# all copies or substantial portions of the Software.
#
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
# FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
# AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
# LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
# OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
# THE SOFTWARE.
#
###############################################################################

# The library module and its parts (enum and type declarations, interface blocks,
# check routine), built on the element-level emitters of emit.jl. gen_files
# (assemble.jl) decides what goes in.

# Render a module into `<dir>/<base>.F90` and return the path written. Always .F90
# (preprocessed), even without #ifdef, so the file name does not depend on the
# options. A stale `<base>.f90` is removed so the directory never holds two
# definitions of the same module.
function write_module_file(render, dir::AbstractString, base::AbstractString) :: String
  buf = IOBuffer()
  render(buf)
  txt = String(take!(buf))
  other = joinpath(dir, "$(base).f90")
  isfile(other) && rm(other)
  path = joinpath(dir, "$(base).F90")
  write(path, txt)
  return path
end

function _emit_module_procedure(io, procs::Vector{String})
  if length(procs) == 1
    println(io, "    module procedure $(procs[1])")
  else
    println(io, "    module procedure &")
    for (i, p) in enumerate(procs)
      println(io, "      $(p)" * (i < length(procs) ? ",&" : ""))
    end
  end
end

# A named `interface <fname>` block whose bind(C) specific is `<fname>_`, plus the
# given module procedures. The argument and result types are taken from `f` as is.
function emit_named_interface(io, f::FuncInfo, meta::LibMeta;
                              fname::String = f.name,
                              module_procs::Vector{String} = String[],
                              module_procs_assumed::Vector{String} = String[],
                              module_procs_always::Vector{String} = String[],
                              alias_of::Union{Nothing,String} = nothing,
                              raw_in_generic::Bool = true)
  sub    = fname * "_"
  kindw  = f.is_void ? "subroutine" : "function"
  joined = join((a.name for a in f.args), ",")
  csym   = bind_symbol(f.name, meta)   # differs from f.name for a forwarding macro

  emit_specific(g, subname) = begin
    emit_bind_signature(io, "    $(kindw) $(subname)($(joined))", "bind(c, name=\"$(csym)\")", "        ")
    println(io, "      use iso_c_binding")
    # The enums, types and handles live in the host module (and sibling names are
    # `use`d there), and an interface body only sees the host through IMPORT
    # (which must follow any USE and precede IMPLICIT NONE).
    println(io, "      import")
    println(io, "      implicit none")
    g.is_void || println(io, "      $(g.ret_ftype) :: $(subname)")
    for a in g.args
      if a.suffix == "(*)"
        println(io, "      $(a.ftype) :: $(a.name)(*)")
      else
        println(io, "      $(a.ftype)$(replace(a.suffix, ", value" => ",value")) :: $(a.name)")
      end
    end
    println(io, "    end $(kindw)")
  end

  if alias_of !== nothing
    # Versioned alias: reuse the target's bind(C) specific, already declared.
    println(io, "  interface $(fname)")
    raw_in_generic && println(io, "    procedure $(alias_of)_")
  elseif raw_in_generic
    println(io, "  interface $(fname)")
    emit_specific(f, sub)
  else
    # The bind(C) specific stays callable as `<fname>_`, but outside the generic: the
    # generic's module procedure has the same arguments (see wants_opt).
    println(io, "  interface")
    emit_specific(f, sub)
    println(io, "  end interface")
    println(io, "")
    println(io, "  interface $(fname)")
  end

  # Plain F2003 forms (_typed, _opt, _devptr), listed outside the array guard.
  # They are module procedures, not second bind(C) specifics: F2018 19.2 allows one
  # interface per binding label.
  if !isempty(module_procs_always)
    println(io, "")
    _emit_module_procedure(io, module_procs_always)
  end
  # Array overloads, guarded by tier: USE_ASSUMED_SHAPE selects the per-rank set
  # (F2008), USE_ASSUMED_RANK the dimension(..) form (F2018). The two cannot coexist
  # in one generic (an assumed-rank dummy is not distinguishable by rank).
  if !isempty(module_procs) && ARRAY_IFACES !== :none
    println(io, "")
    if !isempty(module_procs_assumed) && module_procs_assumed != module_procs
      # Must match the guard of the bodies in emit_wrappers_body, or the generic
      # names procedures the module did not compile.
      emit_tier_guard(io,
        o -> _emit_module_procedure(o, module_procs_assumed),
        o -> _emit_module_procedure(o, module_procs))
    else
      # No distinct assumed-rank form: the same overloads serve both tiers.
      emit_either_tier(io, o -> _emit_module_procedure(o, module_procs))
    end
  end
  println(io, "  end interface")
  println(io, "")
end

# One generic per function, `interface X` around its bind(C) specific `X_` (as in
# hipfort), so adding an overload later never changes what X or X_ is. Then the
# versioned aliases, after their target's generic, whose specifics they name.
function emit_interface_body(io, funcs::Vector{FuncInfo}, meta::LibMeta,
                             aliases::Dict{String,String} = Dict{String,String}())
  byname = Dict(f.name => f for f in funcs)

  # Versioned aliases: the short name bound to the versioned C symbol
  # (hipGetDeviceProperties -> hipGetDevicePropertiesR0600).
  alias_pairs = Tuple{String,String}[]
  for (target, short) in sort(collect(aliases))
    haskey(byname, target) || continue
    haskey(byname, short)  && continue
    push!(alias_pairs, (target, short))
  end
  !isempty(alias_pairs) && @info "Added $(length(alias_pairs)) versioned-alias interface(s)"

  for f in funcs
    emit_generic(io, f, meta)
  end
  # An alias is a generic naming its target's procedures, never a second bind(C)
  # interface on the target's binding label (F2018 19.2).
  for (target, short) in alias_pairs
    emit_generic(io, byname[target], meta; alias=short)
  end
end

# The enum declarations of the module's specification part: one `enum, bind(c)`
# block per C enum, plus integer parameters for the #define constants.

# `-2147483648` overflows before the minus applies, so INT_MIN is `-2147483647 - 1`.
c_int_literal(val) = val == -2147483648 ? "-2147483647 - 1" : string(val)

function emit_enum_decls(io, enums::Vector{EnumInfo},
                         macros::Vector{Pair{String,Int64}} = Pair{String,Int64}[])
  # Fortran names are case-insensitive: drop the #defines that clash with an enumerator.
  seen = Set{String}()
  for e in enums, (nm, _) in e.constants; push!(seen, lowercase(nm)); end
  fresh = [(nm, val) for (nm, val) in macros if lowercase(nm) ∉ seen]

  for e in enums
    !isempty(e.name) && println(io, "  ! $(e.name)")
    println(io, "  enum, bind(c)")
    for (nm, val) in e.constants
      println(io, "    enumerator :: $(nm) = $(c_int_literal(val))")
    end
    println(io, "  end enum")
    println(io, "")
  end

  if !isempty(fresh)
    for (nm, val) in fresh
      if -2147483648 <= val <= 2147483647
        println(io, "  integer(c_int), parameter :: $(nm) = $(c_int_literal(val))")
      elseif 0 < val <= 4294967295
        # An `unsigned int` flag with the top bit set (hipHostMallocNonCoherent, ...):
        # emit the same 32 bits as a signed c_int so it can be passed to the
        # `integer(c_int), value :: flags` dummy, INT_MIN spelled as c_int_literal does.
        signed = val - 4294967296
        lit = c_int_literal(signed)
        println(io, "  integer(c_int), parameter :: $(nm) = $(lit)  ! 0x$(string(val, base=16))")
      else
        println(io, "  integer(c_int64_t), parameter :: $(nm) = $(val)_c_int64_t")
      end
    end
    println(io, "")
  end
end

# `w` cut to `n` characters with "...". A code span keeps both delimiters, so the
# shortened `span...` is still one code span.
function shorten_doc_word(w::AbstractString, n::Int) :: String
  d = startswith(w, "``") ? "``" : startswith(w, "`") ? "`" : ""
  isempty(d) && return first(w, n - 3) * "..."
  return d * first(chop(w; head = length(d), tail = 0), n - 3 - 2 * length(d)) * "..." * d
end

# A field comment as !> lines of at most `maxcol` columns. Backtick code spans stay
# whole, as in the docstrings (a span split across lines confuses Doxygen), and a
# word longer than a line is cut with "...", inside its backticks for a code span.
# A line ending in a backslash gets a `%`, as in the docstrings: hipFORT's docs build
# runs `gfortran -E -cpp`, which would splice the next line (the field) into it.
function field_doc_lines(indent::String, doc::AbstractString; maxcol::Int = 128) :: Vector{String}
  prefix = indent * "!>"
  maxcol -= 1                            # room for the `%` of a trailing backslash
  room   = maxcol - length(prefix) - 1
  out    = String[]
  cur    = prefix
  for m in eachmatch(r"``.*?``[.,;:!?]*|`[^`]*`[.,;:!?]*|\S+", doc)
    w = length(m.match) > room ? shorten_doc_word(m.match, room) : String(m.match)
    if cur != prefix && length(cur) + 1 + length(w) > maxcol
      push!(out, cur); cur = prefix
    end
    cur *= " " * w
  end
  cur != prefix && push!(out, cur)
  return [endswith(l, '\\') ? l * "%" : l for l in out]
end

# The default value of a bind(C) component, what `= {}` gives it in C. A component
# of a derived type emitted in the same module (`own`) is `T()`, the defaults of its
# type: without it, a structure constructor would still have to give it a value.
function default_init(ftype::AbstractString, own::AbstractSet{<:AbstractString} = Set{String}()) :: String
  m = match(r"^type\((\w+)\)$", ftype)
  m !== nothing && m[1] in own && return " = $(m[1])()"
  if startswith(ftype, "integer(") || startswith(ftype, "real(") || startswith(ftype, "complex(")
    return " = 0"
  elseif startswith(ftype, "logical(")
    return " = .false."
  elseif ftype == "type(c_ptr)"
    return " = c_null_ptr"
  elseif ftype == "type(c_funptr)"
    return " = c_null_funptr"
  elseif startswith(ftype, "character(")
    return " = c_null_char"
  end
  return ""
end

# The bind(C) derived type declarations of the module's specification part. Every
# component has a default value: the one of the type's `*_INITIALIZER` macro when
# the headers define one (STRUCT_INITIALIZERS), otherwise zero or a null pointer,
# so that a declared variable holds what C's `= {}` or the macro would give it.
function emit_type_decls(io, structs::Vector{StructInfo})
  own = Set(s.name for s in structs)
  emit_struct(s) = begin
    println(io, "  type, bind(c) :: $(s.name)")
    macro_inits = get(STRUCT_INITIALIZERS[], s.name, String[])
    for (i, f) in enumerate(s.fields)
      # dim3 components default to 1 (as in hipfort), so dim3(320) is a valid constructor.
      init = (s.name == "dim3" && isempty(f.dims)) ? " = 1" :
             (i <= length(macro_inits) && !isempty(macro_inits[i])) ? " = $(macro_inits[i])" :
             default_init(f.ftype, own)
      line = "    $(f.ftype) :: $(f.name)$(f.dims)$(init)"
      if !isempty(f.doc)
        doc = endswith(f.doc, '\\') ? f.doc * "%" : f.doc   # see field_doc_lines
        if length(line) + length(" !< ") + length(doc) <= 128   # keep the line ≤ 132 (ifort-safe)
          line *= " !< $(doc)"
        else
          # Too long for the line: the whole comment as a !> block above the field,
          # which Doxygen attaches to the next declaration, instead of cutting it.
          foreach(l -> println(io, l), field_doc_lines("    ", f.doc))
        end
      end
      println(io, line)
    end
    println(io, "  end type $(s.name)")
  end
  for s in structs
    emit_struct(s)
    println(io, "")
  end
end

# The library's success status code. Prefer a zero-valued one prefixed by the
# library name (hipSPARSE also sees hipSuccess), then any success code (rocSOLVER
# reuses rocblas_status_success).
function find_success_const(enums::Vector{EnumInfo}, libname::String)
  up = uppercase(libname)
  pref_any = nothing
  any_zero = nothing
  any_one  = nothing
  for e in enums, (nm, val) in e.constants
    endswith(lowercase(nm), "success") || continue
    isown = startswith(uppercase(nm), up)
    isown && val == 0 && return nm
    isown && pref_any === nothing && (pref_any = nm)
    val == 0 && any_zero === nothing && (any_zero = nm)
    any_one === nothing && (any_one = nm)
  end
  return something(pref_any, any_zero, any_one, Some(nothing))
end

# The other enumerators of the status enum holding `success`, one name per value
# (a `select case` value may appear only once; some status enums carry aliases).
# Empty when the success constant is not defined here.
function status_names(enums::Vector{EnumInfo}, success::String)
  for e in enums
    vals = Dict(lowercase(nm) => v for (nm, v) in e.constants)
    haskey(vals, lowercase(success)) || continue
    sval = vals[lowercase(success)]
    seen = Set{Int64}([sval])
    names = String[]
    for (nm, v) in e.constants
      v ∈ seen && continue
      push!(seen, v); push!(names, nm)
    end
    return names
  end
  return String[]
end

# The declaration of the status name of a <lib>Check, as long as the longest
# name. A fixed length rather than `character(len=:), allocatable`: the Cray
# compiler warns that a deferred-length name may be used unallocated (ftn-7206),
# even when an assignment allocates it first.
check_name_decl(names::Vector{String}) =
  "character(len=$(maximum(length, [names; "unknown status"]))) :: name"

# The failure branch of a <lib>Check: print the status name (or just the code
# without names). A `select case` rather than a call to the library's to-string
# function, which not every library provides. `name` is set before the
# `select case` rather than in a `case default`, so it is set on every path.
# [check] nonfatal: the status codes, besides the success one, that do not stop
# the program (ncclInProgress of a non-blocking RCCL communicator).
function check_nonfatal(cfg::Dict)
  raw = get(get(cfg, "check", Dict()), "nonfatal", String[])
  if !(raw isa AbstractVector) || !all(c -> c isa AbstractString && occursin(r"^\w+$", c), raw)
    error("[check] nonfatal of $(cfg["general"]["name"]): expected a list of status names, " *
          "such as [\"ncclInProgress\"], got $(repr(raw))")
  end
  return String.(raw)
end

# [check] nonfatal checked before anything is written: each status must be one
# the check routine names (a status of the success constant's enum, so it comes
# from the module that defines that constant). Returns the statuses as the enum
# spells them, which the emitter uses (an enum_rename then renames them with
# their declaration).
function validate_nonfatal(cfg::Dict, success, check_names::Vector{String})
  nf = check_nonfatal(cfg)
  isempty(nf) && return nf
  lib = cfg["general"]["name"]
  success === nothing && error("[check] nonfatal of $(lib): the library has no success status")
  # Fortran names are case-insensitive.
  canon = Dict(lowercase(c) => c for c in check_names)
  bad = [c for c in nf if !haskey(canon, lowercase(c))]
  isempty(bad) || error("[check] nonfatal of $(lib): $(join(bad, ", ")) is not a status of the " *
                        "enum of $(success) (an alias of another status is not either)")
  return unique([canon[lowercase(c)] for c in nf])
end

# The `if` of a check routine: it stops on any status but the success one and the
# nonfatal ones. Too long for one line, each nonfatal status gets its own.
function emit_check_if(io, ind::String, success::String, nonfatal::Vector{String})
  if !isempty(nonfatal)
    note = "$(ind)! Not a failure: $(join(nonfatal, ", "))."
    println(io, length(note) <= FORTRAN_MAX_COL ? note :
                "$(ind)! Not a failure: the statuses after the first one below.")
  end
  conds = ["status /= $(c)" for c in [success; nonfatal]]
  line = "$(ind)if ($(join(conds, " .and. "))) then"
  length(line) <= FORTRAN_MAX_COL && (println(io, line); return)
  println(io, "$(ind)if ($(conds[1]) &")
  for (i, c) in enumerate(conds[2:end])
    println(io, "$(ind)    .and. $(c)" * (i == length(conds) - 1 ? ") then" : " &"))
  end
end

function emit_check_failure(io, ind::String, label::String, names::Vector{String})
  if isempty(names)
    println(io, "$(ind)write (*, *) \"$(label) ERROR: code = \", status")
    return
  end
  println(io, "$(ind)name = \"unknown status\"")
  println(io, "$(ind)select case (status)")
  for nm in names
    println(io, "$(ind)case ($(nm))")
    println(io, "$(ind)  name = \"$(nm)\"")
  end
  println(io, "$(ind)end select")
  println(io, "$(ind)write (*, \"(a,i0,a)\") \"$(label) ERROR: \" // trim(name) // \" (code \", status, \")\"")
end

const USE_LINE = r"^\s*use\s*(?:,\s*intrinsic\s*::)?\s*(\w+)\s*$"i

# The `use` lines of the interface bodies and module procedures in `body` that the
# module makes redundant: a module procedure sees the module by host association,
# and an interface body through IMPORT. ftn (HPE Cray) reads a module again for
# each `use`, which made a module of thousands of interfaces and wrappers take an
# hour to compile, against seconds without; gfortran and amdflang are 2 to 3
# times faster too.
#
# Only a `use <module>` of a module that `hoistable(module)` accepts goes; a
# `use ..., only:` stays, before the IMPORT. The `use` lines of a scope are the
# ones just above its `implicit none`, and a preprocessor line ends them, so a
# conditional `use` stays as it was. Returns the new body and the modules whose
# `use` lines went.
function hoist_scope_uses(body::AbstractString, hoistable::Function)
  lines = split(body, '\n')
  keep = trues(length(lines))
  add_import = falses(length(lines))   # an IMPORT before this `implicit none`
  hoisted = Set{String}()
  in_iface = 0
  for (i, l) in enumerate(lines)
    if occursin(r"^\s*(abstract\s+)?interface(\s|$)"i, l)
      in_iface += 1
    elseif occursin(r"^\s*end\s+interface"i, l)
      in_iface -= 1
    end
    occursin(r"^\s*implicit\s+none\s*$"i, l) || continue
    first = i
    while first > 1 && occursin(r"^\s*(use|import)\b"i, lines[first - 1])
      first -= 1
    end
    first == i && continue
    dropped = false
    has_import = false
    for j in first:i-1
      occursin(r"^\s*import\b"i, lines[j]) && (has_import = true; continue)
      m = match(USE_LINE, lines[j])
      if m !== nothing && hoistable(lowercase(m.captures[1]))
        keep[j] = false
        dropped = true
        push!(hoisted, lowercase(m.captures[1]))
      end
    end
    dropped && in_iface > 0 && !has_import && (add_import[i] = true)
  end
  out = String[]
  for (i, l) in enumerate(lines)
    add_import[i] && push!(out, match(r"^\s*", l).match * "import")
    keep[i] && push!(out, l)
  end
  return join(out, '\n'), hoisted
end

# The library module: the declarations (`decls`), the interfaces and the wrappers,
# with the <lib>Check routine (`check_routine`, if any) among its procedures. The
# hooks are called as `hook(io)`.
function gen_module_file(io, cfg::Dict, meta::LibMeta,
                         funcs::Vector{FuncInfo}, aliases::Dict{String,String};
                         decls::Function,
                         extra_generics::Union{Nothing,Function} = nothing,
                         extra_wrappers::Union{Nothing,Function} = nothing,
                         extra_uses::Vector{String} = String[],
                         check_routine::Union{Nothing,Function} = nothing)
  libname = cfg["general"]["name"]
  emit_license_header(io)
  println(io, "module $(libname)")
  # The interface bodies IMPORT from this module, so names borrowed from a sibling
  # library (rocSOLVER uses rocBLAS's status) are `use`d here, one narrow
  # `use, only:` per sibling, wrapped to stay within 132 columns.
  for u in sibling_module_uses(funcs, libname, meta; extra=extra_uses); println_wrapped(io, "  use $(u)", "    "); end
  println(io, "  use, intrinsic :: iso_c_binding")
  println(io, "  implicit none")
  println(io, "")
  # The scopes' `use iso_c_binding` go: the module has it (see hoist_scope_uses).
  bio = IOBuffer()
  gen_module_body(bio, cfg, meta, funcs, aliases; decls, extra_generics,
                  extra_wrappers, check_routine)
  print(io, first(hoist_scope_uses(String(take!(bio)), ==("iso_c_binding"))))
  println(io, "end module $(libname)")
end

# The declarations, interfaces and procedures of the library module, down to
# `end module` (see gen_module_file).
function gen_module_body(io, cfg::Dict, meta::LibMeta, funcs::Vector{FuncInfo},
                         aliases::Dict{String,String}; decls::Function,
                         extra_generics::Union{Nothing,Function},
                         extra_wrappers::Union{Nothing,Function},
                         check_routine::Union{Nothing,Function})
  decls(io)
  emit_interface_body(io, funcs, meta, aliases)
  extra_generics !== nothing && extra_generics(io)
  # The check routine and the _typed bodies are plain F2003: their `contains` sits
  # outside the array guard, as their generics do.
  opened_contains = false
  if check_routine !== nothing || needs_typed(funcs, meta)
    println(io, "")
    println(io, "  contains")
    println(io, "")
    check_routine !== nothing && check_routine(io)
    needs_typed(funcs, meta) && emit_typed_body(io, funcs, meta)
    opened_contains = true
  end
  # Skipped as a whole under ARRAY_IFACES=:none, so no empty `#if` or bare
  # `contains` is left behind. Both tiers resolve to the wrappers emitted here.
  if ARRAY_IFACES !== :none && (needs_wrappers(funcs, meta) || extra_wrappers !== nothing)
    println(io, "")
    GUARDED_IFACES && println(io, "#if defined(USE_ASSUMED_SHAPE) || defined(USE_ASSUMED_RANK)")
    opened_contains || println(io, "  contains")
    println(io, "")
    needs_wrappers(funcs, meta) && emit_wrappers_body(io, funcs, meta)
    extra_wrappers !== nothing && extra_wrappers(io)
    GUARDED_IFACES && println(io, "#endif")
  end
end
