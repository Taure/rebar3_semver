-module(rebar3_semver).
-moduledoc """
rebar3 plugin entry point. Registers the `semver` provider.
""".

-export([init/1]).

-doc false.
init(State) ->
    rebar3_semver_prv:init(State).
