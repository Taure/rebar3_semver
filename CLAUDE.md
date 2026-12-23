# rebar3_semver

rebar3 plugin: diffs the public API of an Erlang project against a git ref
and says which semver bump the change needs.

## Rules

- `docs/rules.md` is the contract. A change to how a difference is
  classified changes that file in the same PR, and the fixture test that
  pins it.
- Syntactic only. When syntax cannot decide, the answer is `review`, never
  a guess at `major` or `patch`. `review` never fails a check.
- The base build lives in a git worktree under `_build/semver` and is
  always removed afterwards, on failure too. Never touch the user's
  checkout, index or branches.
- No `os:cmd`: run git and rebar3 through `open_port` with an argument
  list. Refs starting with `-` are refused.
- No dependencies. Only OTP and what rebar3 provides at runtime.
- `vsn` comes from git tags. Never edit it in the `.app.src`.

## Layout

- `src/rebar3_semver_api.erl` reads an API from beams and headers
- `src/rebar3_semver_type.erl` normalises type forms, decides containment
- `src/rebar3_semver_diff.erl` classifies differences
- `src/rebar3_semver_git.erl` builds a ref in a worktree
- `src/rebar3_semver_check.erl` runs a comparison
- `src/rebar3_semver_prv.erl` the provider
- `test/fixtures/lib/{v1,v2}` one app in two versions, one change per rule
- `test/fixtures/demo/{v1,v2}` a rebar3 project the CT suite commits to a
  throwaway git repo and runs the plugin against

## Commands

```sh
rebar3 fmt
rebar3 xref
rebar3 eunit
rebar3 ct
rebar3 dialyzer
rebar3 as test,eqwalizer compile && elp eqwalize-all --bail-on-error
rebar3 ex_doc
```
