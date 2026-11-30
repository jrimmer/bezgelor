defmodule BezgelorWorld.Spell.AuraPackets do
  @moduledoc """
  The packets a unit's aura events (`BezgelorWorld.Spell.Auras`) send to
  whoever sees the unit, each encoded once:

    * crowd control applied / removed: ServerEntityCCStateSet /
      ServerEntityCCStateRemove (with the cast and effect unique ids);
    * an application gone (every aura of that cast on the unit removed):
      ServerSpellBuffRemoveSingle when its time ran out, else
      ServerSpellBuffRemove, for the cast and the unit (the client's handler
      0x1405a5aa0 drops the cast's entry for the unit, and with it the buff
      icon). An aura that expires while others of its cast stay is left to
      the client's own timer (the ServerSpellGo entry carried its
      TimeRemaining);
    * a stack count: ServerSpellBuffsUpdate (0x1405a5980 sets the count).

  Applied buffs need no packet of their own: the cast's ServerSpellGo lists
  each effect on each target with its TimeRemaining, which is how the client
  shows them (NexusForever's ServerSpellBuffsAdd only re-applies an active
  spell's effects to a target).
  """

  alias BezgelorProtocol.PacketWriter

  alias BezgelorProtocol.Packets.World.{
    ServerEntityCCStateRemove,
    ServerEntityCCStateSet,
    ServerSpellBuffRemove,
    ServerSpellBuffRemoveSingle,
    ServerSpellBuffsUpdate
  }

  @type outbound :: [{atom(), binary()}]

  @doc """
  Packets for `events` on unit `guid`; `auras` is its container after them
  (to tell whether a cast still has auras on the unit).
  """
  @spec for_events(non_neg_integer(), [BezgelorWorld.Spell.Auras.event()], map()) :: outbound()
  def for_events(guid, events, auras) do
    remaining = auras |> Map.values() |> MapSet.new(&Map.get(&1, :cast_key))

    {packets, _gone} =
      Enum.reduce(events, {[], MapSet.new()}, fn
        {:added, %{cc_state: cc} = aura}, {acc, gone} when is_integer(cc) ->
          {[cc_set(guid, aura) | acc], gone}

        {:removed, aura, reason}, {acc, gone} ->
          acc = if is_integer(aura[:cc_state]), do: [cc_remove(guid, aura) | acc], else: acc
          key = Map.get(aura, :cast_key)

          if MapSet.member?(remaining, key) or MapSet.member?(gone, key) do
            {acc, gone}
          else
            {[buff_remove(guid, aura, reason) | acc], MapSet.put(gone, key)}
          end

        {:stacks, aura, count}, {acc, gone} ->
          {[stacks(guid, aura, count) | acc], gone}

        _event, acc ->
          acc
      end)

    Enum.reverse(packets)
  end

  @doc """
  The message that one cast's lasting effects left one unit: a buff whose time
  ran out (`:expired`) is ServerSpellBuffRemoveSingle, any other removal
  ServerSpellBuffRemove.
  """
  def buff_remove(guid, aura, reason \\ :removed)

  def buff_remove(guid, aura, :expired),
    do: encode(%ServerSpellBuffRemoveSingle{server_unique_id: Map.get(aura, :cast_id, 0), target_id: guid})

  def buff_remove(guid, aura, _reason),
    do: encode(%ServerSpellBuffRemove{server_unique_id: Map.get(aura, :cast_id, 0), targets: [guid]})

  defp stacks(guid, aura, count),
    do:
      encode(%ServerSpellBuffsUpdate{
        buffs: [%{server_unique_id: Map.get(aura, :cast_id, 0), target_id: guid, count: count}]
      })

  defp cc_set(guid, aura),
    do:
      encode(%ServerEntityCCStateSet{
        unit_id: guid,
        cc_type: aura.cc_state,
        spell_effect_unique_id: aura.effect_unique_id
      })

  defp cc_remove(guid, aura),
    do:
      encode(%ServerEntityCCStateRemove{
        unit_id: guid,
        cc_type: aura.cc_state,
        spell_cast_unique_id: Map.get(aura, :cast_id, 0),
        spell_effect_unique_id: aura.effect_unique_id
      })

  defp encode(%module{} = packet) do
    {:ok, writer} = module.write(packet, PacketWriter.new())
    {module.opcode(), PacketWriter.to_binary(writer)}
  end
end
