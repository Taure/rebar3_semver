-module(rebar3_semver_version).
-moduledoc """
Versions, bump levels and conventional-commit titles.

Levels are compared directly, at 0.x as at 1.x: a breaking change needs
`major` even before 1.0, which is what git-cliff (and with it erlang-ci's
release workflow) does by default.
""".

-export([parse/1, bump/2, latest/1, level/1, title/1, enough/2, format/1]).

-export_type([version/0, level/0]).

-doc "A version as `{Major, Minor, Patch}`.".
-type version() :: {non_neg_integer(), non_neg_integer(), non_neg_integer()}.
-doc "A semver bump level.".
-type level() :: major | minor | patch.

-doc """
Parses `1.2.3` or `v1.2.3`. A pre-release or build suffix is ignored.

```erlang
1> rebar3_semver_version:parse("v1.2.3-rc.1").
{ok,{1,2,3}}
2> rebar3_semver_version:parse(~"1.2").
error
```
""".
-spec parse(string() | binary()) -> {ok, version()} | error.
parse(Text) ->
    Re = "^v?(0|[1-9][0-9]*)\\.(0|[1-9][0-9]*)\\.(0|[1-9][0-9]*)([-+].*)?$",
    case re:run(Text, Re, [{capture, [1, 2, 3], list}]) of
        {match, [Ma, Mi, Pa]} ->
            {ok, {
                list_to_integer(Ma), list_to_integer(Mi), list_to_integer(Pa)
            }};
        nomatch ->
            error
    end.

-doc """
The next version after `Version` for a change at `Level`.

```erlang
1> rebar3_semver_version:bump({1, 2, 3}, minor).
{1,3,0}
2> rebar3_semver_version:bump({0, 4, 1}, major).
{1,0,0}
```
""".
-spec bump(version(), level()) -> version().
bump({Ma, _, _}, major) -> {Ma + 1, 0, 0};
bump({Ma, Mi, _}, minor) -> {Ma, Mi + 1, 0};
bump({Ma, Mi, Pa}, patch) -> {Ma, Mi, Pa + 1}.

-doc """
The highest semver tag in `Tags`.

```erlang
1> rebar3_semver_version:latest([~"v1.2.0", ~"v1.10.0", ~"latest"]).
{ok,"v1.10.0"}
2> rebar3_semver_version:latest([~"latest"]).
none
```
""".
-spec latest([binary()]) -> {ok, string()} | none.
latest(Tags) ->
    case
        lists:sort([
            {V, T}
         || <<$v, _/binary>> = T <- Tags, {ok, V} <- [parse(T)]
        ])
    of
        [] -> none;
        Sorted -> {ok, binary_to_list(element(2, lists:last(Sorted)))}
    end.

-doc """
Parses a level name.

```erlang
1> rebar3_semver_version:level(~"Minor").
{ok,minor}
```
""".
-spec level(string() | binary()) -> {ok, level()} | error.
level(Name) when is_binary(Name) ->
    level(binary_to_list(Name));
level(Name) ->
    case string:lowercase(Name) of
        "major" -> {ok, major};
        "minor" -> {ok, minor};
        "patch" -> {ok, patch};
        _ -> error
    end.

-doc """
The level a conventional-commit title releases at: `!` or `BREAKING CHANGE`
is major, `feat` minor, any other type patch.

```erlang
1> rebar3_semver_version:title("feat(api)!: drop foo/1").
{ok,major}
2> rebar3_semver_version:title(~"feat: add bar/2").
{ok,minor}
3> rebar3_semver_version:title("fix: typo").
{ok,patch}
4> rebar3_semver_version:title("update readme").
error
```
""".
-spec title(string() | binary()) -> {ok, level()} | error.
title(Title) ->
    Re = "^([A-Za-z]+)(\\([^)]*\\))?(!)?: ",
    Breaking = string:find(Title, "BREAKING CHANGE") =/= nomatch,
    case re:run(Title, Re, [{capture, [1, 3], list}]) of
        {match, [_, "!"]} -> {ok, major};
        {match, _} when Breaking -> {ok, major};
        {match, [Type, _]} -> {ok, type(string:lowercase(Type))};
        nomatch -> error
    end.

type("feat") -> minor;
type(_) -> patch.

-doc """
Whether a release at `Planned` covers a change that requires `Required`.

```erlang
1> rebar3_semver_version:enough(minor, patch).
true
2> rebar3_semver_version:enough(minor, major).
false
```
""".
-spec enough(level(), level()) -> boolean().
enough(Planned, Required) ->
    rank(Planned) >= rank(Required).

rank(patch) -> 1;
rank(minor) -> 2;
rank(major) -> 3.

-doc """
Formats a version as `X.Y.Z`.

```erlang
1> rebar3_semver_version:format({1, 2, 3}).
<<"1.2.3">>
```
""".
-spec format(version()) -> binary().
format({Ma, Mi, Pa}) ->
    iolist_to_binary(
        lists:join(~".", [integer_to_binary(N) || N <- [Ma, Mi, Pa]])
    ).
