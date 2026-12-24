-module(rebar3_semver_check).
-moduledoc """
Compares the API of a project at a base ref with its API at a head, either
the compiled working tree or another ref.
""".

-export([run/1, verdict/2]).

-export_type([opts/0, result/0]).

-doc """
What to compare. `base` is a ref or `latest`, the highest `vX.Y.Z` tag.
`head` is a ref or `current`, the applications in `current`.
""".
-type opts() :: #{
    dir := file:filename(),
    base := latest | string(),
    head := current | string(),
    current := [rebar3_semver_api:app()]
}.
-doc """
The outcome of a comparison: the refs compared, the base version and the
next one if the base is a version tag, the bump required and every change.
""".
-type result() :: #{
    base := binary(),
    head := binary(),
    base_version := binary() | null,
    next_version := binary() | null,
    required := rebar3_semver_version:level(),
    changes := [rebar3_semver_diff:change()]
}.

-doc """
Runs the comparison. Returns `no_base` when `base` is `latest` and the
project has no `vX.Y.Z` tag yet.
""".
-spec run(opts()) -> {ok, result()} | no_base | {error, term()}.
run(#{dir := Dir, base := Base0, head := Head} = Opts) ->
    maybe
        {ok, Base} ?= base(Dir, Base0),
        {ok, Old} ?= at(Dir, Base),
        {ok, New} ?= head(Opts),
        Changes = rebar3_semver_diff:diff(Old, New),
        {ok, result(Base, Head, Changes)}
    end.

-doc """
`ok` when a release at `Planned` covers what the result requires,
otherwise the error to report.
""".
-spec verdict(result(), rebar3_semver_version:level()) ->
    ok | {error, {too_small, rebar3_semver_version:level(), result()}}.
verdict(#{required := Required} = Result, Planned) ->
    case rebar3_semver_version:enough(Planned, Required) of
        true -> ok;
        false -> {error, {too_small, Planned, Result}}
    end.

base(Dir, latest) ->
    case rebar3_semver_git:latest_tag(Dir) of
        none -> no_base;
        Other -> Other
    end;
base(_, Ref) ->
    {ok, Ref}.

head(#{head := current, current := Apps}) ->
    {ok, rebar3_semver_api:extract(Apps)};
head(#{dir := Dir, head := Ref}) ->
    at(Dir, Ref).

at(Dir, Ref) ->
    case rebar3_semver_git:build(Dir, Ref) of
        {ok, Tree, Apps} ->
            Api = rebar3_semver_api:extract(Apps),
            ok = rebar3_semver_git:remove(Dir, Tree),
            {ok, Api};
        Error ->
            Error
    end.

result(Base, Head, Changes) ->
    Required = rebar3_semver_diff:required(Changes),
    {BaseVersion, Next} =
        case rebar3_semver_version:parse(Base) of
            {ok, V} ->
                {
                    rebar3_semver_version:format(V),
                    rebar3_semver_version:format(
                        rebar3_semver_version:bump(V, Required)
                    )
                };
            error ->
                {null, null}
        end,
    #{
        base => unicode:characters_to_binary(Base),
        head =>
            case Head of
                current -> ~"working tree";
                Ref -> unicode:characters_to_binary(Ref)
            end,
        base_version => BaseVersion,
        next_version => Next,
        required => Required,
        changes => Changes
    }.
