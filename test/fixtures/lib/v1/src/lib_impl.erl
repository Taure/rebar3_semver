-module(lib_impl).
-behaviour(gen_server).
-behaviour(lib_beh).
-export([start_link/0, init/1, handle_call/3, handle_cast/2]).
-export([req/1, args/1]).

start_link() -> gen_server:start_link(?MODULE, [], []).
init([]) -> {ok, #{}}.
handle_call(_, _, S) -> {reply, ok, S}.
handle_cast(_, S) -> {noreply, S}.
req(_) -> ok.
args(_) -> ok.
