-module(rebar3_semver_report).
-moduledoc "Formats a result as text or JSON.".

-export([text/1, json/2]).

-doc "Human-readable report.".
-spec text(rebar3_semver_check:result()) -> iolist().
text(
    #{base := Base, head := Head, required := Required, changes := Changes} = R
) ->
    [
        io_lib:format("~ts -> ~ts~n", [Base, Head]),
        io_lib:format("Required bump: ~ts~ts~n", [upper(Required), next(R)]),
        [group(L, Changes) || L <- [major, review, minor, patch]]
    ].

next(#{base_version := null}) ->
    "";
next(#{base_version := V, next_version := N}) ->
    io_lib:format(" (~ts -> ~ts)", [V, N]).

group(Level, Changes) ->
    case [C || #{level := L} = C <- Changes, L =:= Level] of
        [] -> [];
        Cs -> [io_lib:format("~n~ts~n", [upper(Level)]), [line(C) || C <- Cs]]
    end.

line(#{subject := S, detail := D} = C) ->
    [
        io_lib:format("  ~ts: ~ts~n", [S, D]),
        [io_lib:format("    was: ~ts~n", [O]) || #{old := O} <- [C]],
        [io_lib:format("    now: ~ts~n", [N]) || #{new := N} <- [C]]
    ].

upper(A) -> string:uppercase(atom_to_list(A)).

-doc "JSON report. `Planned` is the level the release is expected at, if known.".
-spec json(rebar3_semver_check:result(), rebar3_semver_version:level() | null) ->
    iodata().
json(Result, Planned) ->
    Ok =
        case Planned of
            null ->
                null;
            _ ->
                rebar3_semver_version:enough(
                    Planned, maps:get(required, Result)
                )
        end,
    json:encode(Result#{planned => Planned, ok => Ok}).
