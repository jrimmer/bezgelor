defmodule BezgelorWorld.LiveEvents.CalendarTest do
  @moduledoc """
  The live event calendar (docs/design/live-events.md): date rules, what is on at a moment, and
  the process that keeps the switch in step with them.
  """
  use ExUnit.Case, async: false

  @moduletag :no_client_data

  alias BezgelorWorld.LiveEvents
  alias BezgelorWorld.LiveEvents.Calendar, as: Cal

  setup do
    keys = [:live_events, :live_event_calendar_on, :live_event_overrides]
    before = for key <- keys, do: {key, Application.fetch_env(:bezgelor_world, key)}
    for key <- keys, do: Application.delete_env(:bezgelor_world, key)

    on_exit(fn ->
      for {key, value} <- before do
        case value do
          {:ok, v} -> Application.put_env(:bezgelor_world, key, v)
          :error -> Application.delete_env(:bezgelor_world, key)
        end
      end
    end)
  end

  defp rules(list), do: Cal.parse(%{"rules" => list})

  defp at(iso) do
    {:ok, time, 0} = DateTime.from_iso8601(iso)
    time
  end

  defp winterfest, do: Cal.rules()

  test "the shipped calendar opens Winterfest from 16 December to 1 January, Pacific time, every year" do
    assert [%{event: "winterfest", yearly: true}] = winterfest()

    for {moment, on} <- [
          {"2026-12-16T07:59:59Z", []},
          {"2026-12-16T08:00:00Z", ["winterfest"]},
          {"2026-12-31T12:00:00Z", ["winterfest"]},
          {"2027-01-01T20:00:00Z", ["winterfest"]},
          {"2027-01-02T07:59:59Z", ["winterfest"]},
          {"2027-01-02T08:00:00Z", []},
          {"2027-06-01T00:00:00Z", []},
          {"2027-12-20T00:00:00Z", ["winterfest"]}
        ] do
      assert Cal.on(winterfest(), at(moment)) == on, moment
    end
  end

  test "a dated rule happens once; a yearly one inside a year; both ends count" do
    once = rules([%{"event" => "winterfest", "start" => "2027-03-01", "end" => "2027-03-02"}])
    assert Cal.on(once, at("2027-03-01T00:00:00Z")) == ["winterfest"]
    assert Cal.on(once, at("2027-03-02T23:59:59Z")) == ["winterfest"]
    assert Cal.on(once, at("2027-03-03T00:00:00Z")) == []
    assert Cal.on(once, at("2028-03-01T12:00:00Z")) == []

    yearly = rules([%{"event" => "a", "start" => "07-10", "end" => "07-12", "yearly" => true}])
    assert Cal.on(yearly, at("2031-07-11T00:00:00Z")) == ["a"]
    assert Cal.on(yearly, at("2031-07-13T00:00:00Z")) == []
  end

  test "a rule that cannot be read is dropped, the others stay" do
    kept =
      rules([
        %{"event" => "a", "start" => "13-40", "end" => "07-12", "yearly" => true},
        %{"event" => "b", "start" => "2027-03-05", "end" => "2027-03-01"},
        %{"start" => "07-10", "end" => "07-12", "yearly" => true},
        %{"event" => "c", "start" => "07-10", "end" => "07-12", "yearly" => true}
      ])

    assert Enum.map(kept, & &1.event) == ["c"]
  end

  test "the process switches the event as the clock passes the ends, under a GM override and beside the configuration" do
    {:ok, clock} = Agent.start_link(fn -> at("2026-12-01T00:00:00Z") end)

    {:ok, pid} =
      Cal.start_link(name: nil, interval_ms: 10, clock: fn -> Agent.get(clock, & &1) end)

    refute LiveEvents.active?("winterfest")

    Agent.update(clock, fn _ -> at("2026-12-17T00:00:00Z") end)
    assert eventually(fn -> LiveEvents.active?("winterfest") end)

    :ok = LiveEvents.override("winterfest", :off)
    Process.sleep(30)
    refute LiveEvents.active?("winterfest")
    :ok = LiveEvents.override("winterfest", :auto)
    assert LiveEvents.active?("winterfest")

    Agent.update(clock, fn _ -> at("2027-01-05T00:00:00Z") end)
    assert eventually(fn -> not LiveEvents.active?("winterfest") end)

    # An event the configuration turns on stays on whatever the dates say.
    Application.put_env(:bezgelor_world, :live_events, ["winterfest"])
    Process.sleep(30)
    assert LiveEvents.active?("winterfest")
    GenServer.stop(pid)
  end

  test "it checks once as it starts" do
    {:ok, pid} =
      Cal.start_link(name: nil, interval_ms: 600_000, clock: fn -> at("2026-12-20T00:00:00Z") end)

    :sys.get_state(pid)
    assert LiveEvents.active?("winterfest")
    GenServer.stop(pid)
  end

  defp eventually(fun, left \\ 100) do
    cond do
      fun.() -> true
      left == 0 -> false
      true -> Process.sleep(10) && eventually(fun, left - 1)
    end
  end
end
