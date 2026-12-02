defmodule BezgelorWorld.Handler.MailMailboxTest do
  @moduledoc """
  A mail without attachments arrives with mailbox unit 0, so the server looks for
  any mailbox within reach (`MailHandler.any_mailbox_in_range?/1`).
  """
  use ExUnit.Case, async: false

  alias BezgelorWorld.Handler.MailHandler
  alias BezgelorWorld.Zone.{Instance, InstanceSupervisor}

  @position {100.0, 0.0, 100.0}
  # EntityType.MailBox
  @mailbox 12

  setup do
    world_id = 950_000 + System.unique_integer([:positive])
    {:ok, _} = InstanceSupervisor.start_instance(world_id, 1, %{id: world_id, name: "Test"})
    on_exit(fn -> InstanceSupervisor.stop_instance(world_id, 1) end)
    {:ok, zone: {world_id, 1}}
  end

  defp session({world_id, instance_id}, position),
    do: %{world_id: world_id, instance_id: instance_id, entity: %{position: position}}

  defp place(zone, entity_type) do
    {:ok, guid} = Instance.spawn_creature(zone, 1, @position)
    Instance.update_creature(zone, guid, &Map.put(&1, :spawn_def, %{entity_type: entity_type}))
    guid
  end

  test "a mailbox within reach counts, one beyond it does not", %{zone: zone} do
    place(zone, @mailbox)

    assert MailHandler.any_mailbox_in_range?(session(zone, {110.0, 0.0, 100.0}))
    refute MailHandler.any_mailbox_in_range?(session(zone, {125.0, 0.0, 100.0}))
  end

  test "another kind of unit beside the player is not a mailbox", %{zone: zone} do
    place(zone, 0)

    refute MailHandler.any_mailbox_in_range?(session(zone, @position))
  end

  test "a player with no zone is at no mailbox" do
    refute MailHandler.any_mailbox_in_range?(%{})
    refute MailHandler.any_mailbox_in_range?(session({999_999_999, 1}, @position))
  end

  test "the connection's mail context answers for a send that names no mailbox", %{zone: zone} do
    place(zone, @mailbox)
    ctx = MailHandler.context(%{session_data: session(zone, @position)}, 1, "Sender")

    assert ctx.near_mailbox?.()
    refute ctx.at_mailbox?.(0)
  end
end
