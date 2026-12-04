defmodule BezgelorWorld.Quest.BeginnerWeaponsmithMaterialsTest do
  @moduledoc """
  Production report 874: a new weaponsmith could not take or hand in "Beginner Weaponsmith
  Materials" (5871) at Weaponsmith Dunpepper (Creature2 21212, Gallow). The quest has no
  objectives and is given and taken back by Dunpepper (auto-complete); its prerequisite 8687 is
  Prerequisite type 19, Weaponsmith (TradeskillTier row 1, tier 1) ">=". The accept reads the
  tiers from the player facts (`BezgelorWorld.Progress.PlayerCache`), which only a salvage filled
  before `Tradeskills.refresh_tiers/1`. This follows the player's path: the real tracker, a learn
  at the trainer, the accept, and a new world entry.

  The last test covers every quest with a tradeskill gate (type 19, directly or through type 11):
  reading real tiers only lets quests through. None of the gates held at tier 0, so none that
  passed before refuses a character with tradeskills now.
  """
  use BezgelorDb.DataCase

  alias BezgelorWorld.Progress
  alias BezgelorWorld.Progress.PlayerCache
  alias BezgelorWorld.Quest.{MemoryStore, QuestLog}
  alias BezgelorWorld.Spell.Prerequisite
  alias BezgelorWorld.Tradeskills
  alias BezgelorWorld.Zone.PlayerQuests

  @weaponsmith 1
  @armorer 12
  @beginner_weaponsmith_materials 5871
  @dunpepper 21_212
  @exile 167

  setup do
    {_account, character} = account_with_character()
    character = %{id: character.id, name: character.name, level: 10}
    MemoryStore.reset(character.id)

    on_exit(fn ->
      Progress.stop(character.id)
      MemoryStore.reset(character.id)
    end)

    %{character: character}
  end

  defp info(c) do
    %{
      character: %{id: c.id, level: 10, race: 1, class: 1, faction_id: @exile, active_path: 0},
      quests: QuestLog.new(),
      guid: 1
    }
  end

  defp accept(c) do
    {info, _out} =
      PlayerQuests.accept(info(c), @beginner_weaponsmith_materials, PlayerQuests.no_item(), %{
        visible_creatures: MapSet.new([@dunpepper])
      })

    QuestLog.quest_state(info.quests, @beginner_weaponsmith_materials)
  end

  # The tracker handles the tiers event on its own process: wait until the facts hold `tradeskill`.
  defp tier(cid, tradeskill) do
    deadline = System.monotonic_time(:millisecond) + 2_000

    Stream.repeatedly(fn -> Map.get(PlayerCache.get(cid).tradeskills, tradeskill) end)
    |> Enum.find(fn tier -> tier != nil or System.monotonic_time(:millisecond) > deadline end)
  end

  test "the quest's gate is Weaponsmith tier 1 or above" do
    assert {:ok, %{prerequisiteId: 8687}} = BezgelorData.Store.get_quest(@beginner_weaponsmith_materials)
    assert {:ok, 0, [{{19, 4, tier_row, _}, _}]} = Prerequisite.trace(8687, %{})
    assert %{tradeSkillId: @weaponsmith, tier: 1} = BezgelorData.Tradeskills.tier_row(tier_row)
  end

  test "a character who just learned Weaponsmith takes and hands it in", %{character: c} do
    {:ok, _} = Progress.start_tracker(self(), c)
    assert accept(c) == nil

    assert {:ok, _packets} = Tradeskills.learn(c, @weaponsmith, 0)
    assert tier(c.id, @weaponsmith) == 1
    # No objectives, auto-complete: Accepted and Achieved at once, ready for Dunpepper.
    assert accept(c) in [1, 2]
  end

  test "a weaponsmith entering the world again takes it without learning anything", %{character: c} do
    {:ok, _} = Progress.start_tracker(self(), c)
    assert {:ok, _} = Tradeskills.learn(c, @weaponsmith, 0)
    assert tier(c.id, @weaponsmith) == 1
    Progress.stop(c.id)
    PlayerCache.delete(c.id)

    {:ok, _} = Progress.start_tracker(self(), c)
    assert tier(c.id, @weaponsmith) == 1
    assert accept(c) in [1, 2]
  end

  test "another tradeskill does not open it", %{character: c} do
    {:ok, _} = Progress.start_tracker(self(), c)
    assert {:ok, _} = Tradeskills.learn(c, @armorer, 0)
    assert tier(c.id, @armorer) == 1
    assert accept(c) == nil
  end

  test "no quest's tradeskill gate held at tier 0 (reading real tiers refuses nothing new)" do
    gates =
      for quest <- BezgelorData.Store.list(:quests),
          id = Map.get(quest, :prerequisiteId, 0),
          id != 0,
          {condition, negated?} <- type19(id, false, 0),
          do: {quest[:id] || quest[:ID], id, condition, negated?}

    # 650 quests in the client data (every Beginner Materials, Basic Crafting, expedition and work order).
    assert length(gates) >= 600

    held_at_zero =
      for {quest, id, {19, comparison, tier_row, _}, negated?} <- gates,
          held_at_zero?(comparison, tier_row) != negated?,
          do: {quest, id}

    assert held_at_zero == []
  end

  defp held_at_zero?(comparison, tier_row) do
    case BezgelorData.Tradeskills.tier_row(tier_row) do
      %{tier: tier} ->
        case comparison do
          1 -> 0 == tier
          2 -> 0 != tier
          3 -> 0 > tier
          4 -> 0 >= tier
          5 -> 0 < tier
          6 -> 0 <= tier
          _ -> false
        end

      # A missing row fails either way.
      nil ->
        false
    end
  end

  # The type-19 conditions of prerequisite `id` with whether a type-11 NotEqual negates them.
  defp type19(_id, _negated?, depth) when depth > 8, do: []

  defp type19(id, negated?, depth) do
    case Prerequisite.trace(id, %{}) do
      {:ok, _flags, conditions} ->
        Enum.flat_map(conditions, fn
          {{19, _, _, _} = condition, _} -> [{condition, negated?}]
          {{11, 2, other, _}, _} -> type19(other, not negated?, depth + 1)
          {{11, _, other, _}, _} -> type19(other, negated?, depth + 1)
          _ -> []
        end)

      :error ->
        []
    end
  end
end
