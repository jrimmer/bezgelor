defmodule BezgelorWorld.GameTime do
  @moduledoc """
  The in-game time of day: one game day (86,400 game seconds) lasts 12,600 real seconds
  (3.5 hours), the season is 4. Each server keeps its own clock; this one runs from the Unix
  epoch, so every zone agrees. Players get it with ServerTimeOfDay when they enter a world,
  and prerequisite 29 reads its hour.
  """

  @day 86_400
  @length_of_day 12_600
  @season 4

  @doc "Game seconds into the current game day (0-86,399)."
  @spec seconds(integer()) :: non_neg_integer()
  def seconds(unix_ms \\ System.os_time(:millisecond)),
    do: rem(div(unix_ms * @day, @length_of_day * 1000), @day)

  @doc "The game hour, a float (0.0-23.99...)."
  @spec hour(integer()) :: float()
  def hour(unix_ms \\ System.os_time(:millisecond)), do: seconds(unix_ms) / 3600

  @doc "The ServerTimeOfDay for now."
  @spec packet() :: struct()
  def packet,
    do: %BezgelorProtocol.Packets.World.ServerTimeOfDay{time_of_day: seconds(), season: @season, length_of_day: @length_of_day}
end
