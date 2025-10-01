-record(boot, {
    boss :: gleam@erlang@process:subject(lukas:boss_msg()),
    k :: integer()
}).
