defmodule BezgelorData.UnitNameGroups do
  @moduledoc """
  The creatures a TargetGroup of type 9 lists.

  The client matches a type 9 group against `unit+0x140`, not against the unit's Creature2 id
  (the check at 0x1403b4960, vtable slot 3 of the quest target checker 0x140b66440; type 1 groups
  use slot 2, `0x1403b4940`, which reads the Creature2 row). The unit's field `+0x140` is set from
  the entity-create packet and from nothing else (0x140456960: `+0x140` is the 18-bit value of the
  packet's third unknown structure when that structure is of type 1, else 0). So for a creature
  named in such a group the client finds no match unless the server sends that structure
  (`BezgelorProtocol.Packets.World.ServerEntityCreate`, `unit_name_id`). A TalkToTargetGroup
  objective of a type 9 group ("Rescue Trapped Aurin", 11515: group 3665 = Frazzle 30923) then
  never offers its talk.

  Which value retail sent is not recorded in any table or capture we have. The value is read as the
  creature's own id: 790 of the 1,223 members of the type 9 groups are Creature2 ids (the rest name
  deleted creatures) and the 51 objectives that use them name those creatures. A designed reading
  (docs/design/designed-values.md, Quests).
  """

  alias BezgelorData.Store

  @type_9 9

  @doc "Whether `creature_id` is listed in a TargetGroup of type 9."
  @spec member?(non_neg_integer()) :: boolean()
  def member?(creature_id) when is_integer(creature_id), do: MapSet.member?(members(), creature_id)
  def member?(_creature_id), do: false

  @doc "The creature ids of every type 9 group."
  @spec members() :: MapSet.t()
  def members do
    case :persistent_term.get({__MODULE__, :members}, nil) do
      nil ->
        groups = Store.list(:target_groups)

        ids =
          for %{type: @type_9} = group <- groups,
              i <- 0..6,
              id = Map.get(group, :"data#{i}", 0),
              is_integer(id) and id != 0,
              into: MapSet.new(),
              do: id

        # Static data not loaded yet (a test without the Store): don't cache.
        if groups != [], do: :persistent_term.put({__MODULE__, :members}, ids)
        ids

      ids ->
        ids
    end
  end

  @doc "Drop the cache (after reloading static data)."
  @spec reset() :: :ok
  def reset do
    :persistent_term.erase({__MODULE__, :members})
    :ok
  end
end
