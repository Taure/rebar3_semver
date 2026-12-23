# rebar3_semver

Tells you which semver bump a change needs, by diffing the public API of an
Erlang project against its last release. Put it in CI and a pull request
that removes a function, narrows a spec or adds a required callback fails
unless its title says it is breaking.

## Quick start

```erlang
{project_plugins, [rebar3_semver]}.
```

```console
$ rebar3 semver
v1.4.0 -> working tree
Required bump: MAJOR (1.4.0 -> 2.0.0)

MAJOR
  my_lib:insert/4: argument 2 narrowed
    was: -spec insert(module(), [atom()], map(), map()) -> {ok, map()}.
    now: -spec insert(module(), atom(), map(), map()) -> {ok, map()}.
  my_lib:legacy/0: function removed
  my_lib_store:fetch/1: required callback added

MINOR
  my_lib:insert/5: function added
```

By default it compares the compiled working tree with the highest `vX.Y.Z`
tag reachable from `HEAD`.

## Options

| Flag | Short | Default | Description |
|------|-------|---------|-------------|
| `--base` | `-b` | latest `vX.Y.Z` tag | Git ref to compare against |
| `--head` | | working tree | Git ref to compare, instead of the working tree |
| `--expect` | `-e` | none | `patch`, `minor` or `major`; fail when the API change needs more |
| `--title` | `-t` | none | Conventional-commit title to take the planned bump from |
| `--format` | `-f` | `text` | `text` or `json` |
| `--output` | `-o` | stdout | Write the report to a file |

```bash
# Fail unless the planned bump covers the API change
rebar3 semver --title "feat!: drop insert/3"
rebar3 semver --expect minor

# Compare two releases
rebar3 semver --base v1.29.1 --head v2.0.0

# Machine-readable
rebar3 semver --format json --output semver.json
```

Without `--expect` or `--title` it only reports. If the project has no
release tag yet there is nothing to compare, and it says so and succeeds.

## In CI

A pull request title is the commit message erlang-ci's release workflow
reads after a squash merge, so checking it is checking the version that
will be cut:

```yaml
semver:
  runs-on: ubuntu-24.04
  if: github.event_name == 'pull_request'
  steps:
    - uses: actions/checkout@v4
      with:
        fetch-depth: 0
    - uses: Taure/erlang-ci@v2.13.1
      with:
        otp-version: '29.2.1'
    - name: Check the semver bump
      env:
        TITLE: ${{ github.event.pull_request.title }}
      run: rebar3 semver --title "$TITLE"
```

`fetch-depth: 0` fetches the tags. Pass the title through an environment
variable, never inline, so a title cannot inject shell.

## How it works

1. Checks the base ref out in a temporary git worktree under
   `_build/semver`, compiles it with rebar3 and removes the worktree
   afterwards. `warnings_as_errors` is dropped there, since an old release
   need not compile warning-free on a newer OTP.
2. Reads the API of both builds from their `.beam` files: exports, specs,
   exported types and callbacks from the debug info, hidden entries from
   the EEP-48 `Docs` chunk and EDoc `@private` / `@hidden` tags, records
   and macros from `include/**/*.hrl`.
3. Classifies every difference by the [rules](docs/rules.md).

The base build needs `debug_info`, which rebar3 turns on by default.

## Rules

[docs/rules.md](docs/rules.md) has the full table. In short:

- **major**: a module, export, exported type, header, record, field or
  macro removed; arity changed; an argument narrowed or a return widened; a
  required callback added or removed; a type made opaque; record fields
  reordered or inserted.
- **minor**: anything added; an argument widened; newly deprecated; an
  optional callback added; a field appended.
- **patch**: no API change, or one callers cannot observe.
- **review**: a spec or type changed in a way syntax cannot decide.
  Reported, never fails.

Levels are compared directly at 0.x too: a breaking change needs `major`,
as with erlang-ci's release workflow.

## Not yet

- Comparing against a Hex release (`--base hex:1.2.3`) instead of a git
  ref.
- Resolving user types, so a spec that changes `t()` is judged by what
  `t()` holds.

## License

Apache-2.0. See [LICENSE](LICENSE).
