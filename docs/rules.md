# Rules

`rebar3 semver` reads the public API of two builds and classifies every
difference. A change is `major`, `minor` or `patch`, or `review` when the
tool can see that something changed but cannot decide from syntax alone
whether it breaks callers. The bump a release needs is the highest of its
`major`, `minor` and `patch` changes. `review` changes are reported and
never fail a check. A release with no API change still needs a patch.

The lint set takes its shape from Rust's
[cargo-semver-checks](https://github.com/obi1kenobi/cargo-semver-checks),
translated to what an Erlang caller can depend on. Where a rule has a
direct counterpart, the table names the cargo-semver-checks lint.

## What counts as public

- Every function a module exports, with its `-spec`.
- Every type in `-export_type`, and whether it is `-opaque`.
- Every `-callback` of a behaviour module, and whether it is in
  `-optional_callbacks`.
- Every `.hrl` under an application's `include/` directory: the records
  and macros the header itself defines.
- `-deprecated` attributes on exported functions.

Left out:

- Modules marked `-moduledoc false`, or `@private` / `@hidden` in the EDoc
  comment before `-module`.
- Functions, types and optional callbacks marked `-doc false`, or
  `@private` / `@hidden` in the EDoc comment before them.
- Exported functions that implement a callback of a behaviour the module
  declares with `-behaviour`. A `gen_server`'s `init/1` is not API.
- `module_info/0,1` and the generated `behaviour_info/1`.

A required callback stays public even under `-doc false`: every
implementation has to define it, documented or not.

Making something hidden that was public is the same as removing it.

## Modules and functions

| Change | Level | cargo-semver-checks |
|---|---|---|
| Module removed, or made hidden | major | `module_missing` |
| Module added | minor | |
| Exported function removed, or made hidden | major | `function_missing` |
| Function arity changed (one arity removed, another added) | major + minor | `function_parameter_count_changed` |
| Exported function added | minor | |
| Function newly `-deprecated` | minor | `function_marked_deprecated` |

Deprecation is minor because [semver 2.0.0](https://semver.org/#spec-item-7)
says so: a minor version "MUST be incremented if any public API
functionality is marked as deprecated".

## Specs

A caller passes arguments in and matches on what comes back. Accepting
fewer arguments or returning more values breaks the caller; accepting more
or returning fewer does not.

| Change | Level |
|---|---|
| An argument type narrowed (some old argument is no longer accepted) | major |
| The return type widened (something new can come back) | major |
| An argument type widened | minor |
| The return type narrowed | patch |
| Spec rewritten with the same types (renamed variables, `when` constraints inlined, aliases) | patch |
| Spec added or removed | patch |
| Spec changed and the containment is not decidable | review |
| The number of spec clauses changed | review |

Clauses are compared in order. When either side is incomparable, the
whole spec is `review`. A definite `major` finding outranks `review`.

### Callbacks

A callback runs the other way round: the behaviour calls the implementer.
The rules flip.

| Change | Level | cargo-semver-checks |
|---|---|---|
| Required callback added | major | the required-trait-method lint |
| Optional callback added | minor | |
| Callback removed | major | `trait_method_missing` |
| Optional callback made required | major | |
| Required callback made optional | minor | |
| Callback argument widened (the behaviour may pass something new) | major | |
| Callback return narrowed (the behaviour accepts less back) | major | |
| Callback return widened | minor | |
| Callback argument narrowed | patch | |
| Callback spec changed, not decidable | review | |

Removing a callback is major even though no implementation stops
compiling: the behaviour stops calling code that implementers wrote, so
their module silently does less than it did.

## Types

| Change | Level |
|---|---|
| Exported type removed, or its arity changed | major |
| Exported type added | minor |
| Transparent type made `-opaque` | major |
| Opaque type made transparent | minor |
| Opaque type's definition changed | patch |
| Transparent type rewritten, same values | patch |
| Transparent type widened, narrowed or otherwise changed | review |

A transparent type appears in argument and return positions alike, so
neither direction is safe in general. The tool reports which way it moved
and leaves the call to a person.

## Public headers

Records are tuples. Code compiled against one header builds and matches
tuples of that shape, and records stored in ETS, Mnesia or on disk, or sent
to a node running another version, keep their old positions.

| Change | Level | cargo-semver-checks |
|---|---|---|
| Header removed | major | |
| Header added | minor | |
| Record removed | major | `struct_missing` |
| Record added | minor | |
| Record field removed | major | `struct_pub_field_missing` |
| Record fields reordered | major | |
| Field inserted before an existing field | major | |
| Field appended after all existing fields | minor | |
| Field type changed | review | |
| Macro removed, or its arity changed | major | `declarative_macro_missing` |
| Macro added | minor | |

Appending a field is minor: source that names fields keeps compiling and
keeps meaning the same thing. Code that matches a record as a plain tuple
of fixed size, or stored records, still needs care.

## What syntax can decide

Types are compared after stripping annotations and annotated variable
names, substituting `when` constraints and expanding aliases (`term()`,
`string()`, `byte()`, `char()`, `binary()`, `node()`, `module()` and
friends). Containment is then decided for:

- unions, member by member;
- `any()` / `term()` at the top and `none()` / `no_return()` at the bottom;
- atom literals, `boolean()` and `atom()`;
- integer literals, ranges, `pos_integer()`, `non_neg_integer()`,
  `neg_integer()`, `integer()`, `float()` and `number()`;
- `[]`, `list(T)`, `nonempty_list(T)`;
- tuples of known size and `tuple()`;
- binaries by their `<<_:M, _:_*N>>` shape;
- maps whose keys are all literals, with `=>` and `:=` fields;
- `pid()`, `port()`, `reference()` and `fun()`.

Two user or remote types are equal only by name. Anything that needs a
type's definition to decide, or a map with non-literal keys, is
`review`.

## Pre-1.0

Levels are compared as they are, at 0.x as at 1.x. A breaking change
needs `major` before 1.0 too. This matches git-cliff's defaults, which
erlang-ci's release workflow uses to cut versions: a `!` commit bumps
0.4.2 to 1.0.0. A project that wants 0.x minors to carry breaking changes
should not pass `--expect` or `--title` before 1.0.

## Conventional-commit titles

`--title` maps a pull request title to the level the release will be cut
at, the same way git-cliff does:

| Title | Level |
|---|---|
| `type!: ...` or `type(scope)!: ...` | major |
| anything containing `BREAKING CHANGE` | major |
| `feat: ...` | minor |
| any other type (`fix`, `chore`, `docs`, ...) | patch |

A title that is not a conventional commit is an error.

## Not covered

The API diff sees signatures, not behaviour. It does not notice:

- a function that keeps its spec but does something different;
- new or removed application environment keys, or options read from a map
  whose spec is `map()`;
- message protocols between processes;
- a raised minimum OTP version or a changed dependency;
- macro bodies and record field defaults.

A `feat:` that changes behaviour without touching the API is still a minor
release. The tool only reports the lowest bump the API diff justifies.
