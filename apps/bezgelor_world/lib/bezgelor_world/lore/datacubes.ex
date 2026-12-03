defmodule BezgelorWorld.Lore.Datacubes do
  @moduledoc """
  A character's datacubes, tales and journals (pure; NexusForever
  `DatacubeManager` / `Datacube`).

  The state maps `{kind, id}` to a progress bit set:

    * kind `:datacube` (NexusForever `DatacubeType.Datacube`, stored as 0): a
      Datacube.tbl row of type 0 (datacube) or 1 (a tale: needs `unlockCount`
      parts);
    * kind `:volume` (`DatacubeType.Journal`, stored as 2): a DatacubeVolume.tbl
      row; bit `i` is the volume's entry `i` (a type 2 Datacube row).

  ## What a pickup adds

  The world object (a Creature2 row with `datacubeId` or `datacubeVolumeId`)
  has a `quest_checklist_idx` in its spawn (ServerEntityCreate sends it): the
  part of the datacube it is, the entry of the journal volume it opens.

    * activating an object **with an activate spell** (Spell4 1817 "Activate",
      a 2 s cast; ClientActivateUnitCast) sets bit `idx`, as NexusForever's
      `OnActivateCast`;
    * activating one **without** (ClientActivateUnit) is NexusForever's
      `OnActivate`, which stores the whole word for a datacube
      (`int.MaxValue`). Here that is only done for a plain datacube (type 0):
      a tale or volume object without a spell still sets bit `idx`, so its
      parts count one by one (designed: NexusForever's `AddDatacube` throws on
      a datacube the character already has, and overwrites a tale's progress).

  Progress only grows by a pickup (bits are or-ed in); a repeated pickup
  changes nothing and sends nothing.

  ## Complete

  What the client does (decompiled handler of ServerDatacubeUpdate): a plain
  datacube and a journal entry are complete once the client has the row; a
  tale (type 1) when the bits set reach its `unlockCount`. A volume is
  complete when every entry is unlocked.
  """

  import Bitwise

  alias BezgelorData.Lore

  @type kind :: :datacube | :volume
  @type t :: %{{kind(), non_neg_integer()} => non_neg_integer()}

  @type change :: %{
          kind: kind(),
          id: non_neg_integer(),
          progress: non_neg_integer(),
          previous: non_neg_integer() | nil,
          complete?: boolean(),
          newly_complete?: boolean(),
          creature_id: non_neg_integer() | nil
        }

  # NexusForever stores the whole word for a plain activation.
  @full_progress 0x7FFF_FFFF

  @doc "A state from stored rows (`%{kind, datacube_id, progress}`, kind 0 datacube / 2 volume)."
  @spec new([map()]) :: t()
  def new(rows) do
    Map.new(rows, fn r -> {{kind_of(r.kind), r.datacube_id}, r.progress} end)
  end

  @doc "Rows for the database."
  @spec rows(t()) :: [map()]
  def rows(state) do
    for {{kind, id}, progress} <- Enum.sort(state), do: %{kind: stored_kind(kind), datacube_id: id, progress: progress}
  end

  def kind_of(0), do: :datacube
  def kind_of(2), do: :volume
  def stored_kind(:datacube), do: 0
  def stored_kind(:volume), do: 2

  @doc "The progress of one, or nil."
  @spec progress(t(), kind(), non_neg_integer()) :: non_neg_integer() | nil
  def progress(state, kind, id), do: Map.get(state, {kind, id})

  @doc """
  The Datacube ids the character knows (prerequisite 218): those it has, and each entry `i` of a
  volume whose progress has bit `i`.
  """
  @spec known_ids(map()) :: MapSet.t(non_neg_integer())
  def known_ids(state) do
    direct = for {{:datacube, id}, _} <- state, into: MapSet.new(), do: id

    from_volumes =
      for {{:volume, volume_id}, progress} <- state,
          {:ok, row} <- [BezgelorData.Store.get(:datacube_volumes, volume_id)],
          i <- 0..15,
          id = Map.get(row, :"datacubeId#{String.pad_leading(Integer.to_string(i), 2, "0")}", 0),
          id != 0,
          (progress &&& 1 <<< i) != 0,
          into: MapSet.new(),
          do: id

    MapSet.union(direct, from_volumes)
  end

  @doc "Is the datacube / volume unlocked at all?"
  @spec has?(t(), kind(), non_neg_integer()) :: boolean()
  def has?(state, kind, id), do: Map.has_key?(state, {kind, id})

  # ---------------------------------------------------------------------------
  # Pickup
  # ---------------------------------------------------------------------------

  @doc """
  The player activated the datacube object `creature_id` whose spawn carries
  `checklist_idx`; `mode` is `:cast` (it has an activate spell) or `:plain`.

  `{:ok, state, [change]}` (one change per datacube / volume the object
  unlocks; it can be both), `:unchanged` when nothing new was unlocked, or
  `{:error, :not_a_datacube | :unknown_datacube}`.
  """
  @spec pickup(t(), non_neg_integer(), non_neg_integer(), :cast | :plain) ::
          {:ok, t(), [change()]} | :unchanged | {:error, atom()}
  def pickup(state, creature_id, checklist_idx, mode) do
    case Lore.creature_datacube(creature_id) do
      nil ->
        {:error, :not_a_datacube}

      object ->
        bit = if checklist_idx in 0..31, do: 1 <<< checklist_idx, else: 1

        targets =
          [{:datacube, object.datacube_id}, {:volume, object.volume_id}]
          |> Enum.reject(fn {_k, id} -> id == 0 end)

        {state, changes, unknown?} =
          Enum.reduce(targets, {state, [], false}, fn {kind, id}, {state, changes, unknown?} ->
            case known(kind, id) do
              nil ->
                {state, changes, true}

              row ->
                add = progress_to_add(kind, row, bit, mode)

                case add(state, kind, id, add, creature_id) do
                  {state, nil} -> {state, changes, unknown?}
                  {state, change} -> {state, [change | changes], unknown?}
                end
            end
          end)

        cond do
          changes != [] -> {:ok, state, Enum.reverse(changes)}
          unknown? -> {:error, :unknown_datacube}
          true -> :unchanged
        end
    end
  end

  defp known(:datacube, id), do: Lore.datacube(id)
  defp known(:volume, id), do: Lore.volume(id)

  defp progress_to_add(:datacube, %{datacubeTypeEnum: 0}, _bit, :plain), do: @full_progress
  defp progress_to_add(_kind, _row, bit, _mode), do: bit

  defp add(state, kind, id, add, creature_id) do
    previous = Map.get(state, {kind, id})
    progress = bor(previous || 0, add)

    if previous == progress do
      {state, nil}
    else
      state = Map.put(state, {kind, id}, progress)
      was = previous != nil and complete?(kind, id, previous)
      now = complete?(kind, id, progress)

      {state,
       %{
         kind: kind,
         id: id,
         progress: progress,
         previous: previous,
         complete?: now,
         newly_complete?: now and not was,
         creature_id: creature_id
       }}
    end
  end

  # ---------------------------------------------------------------------------
  # Grants (GM, portal)
  # ---------------------------------------------------------------------------

  @doc """
  Unlock a datacube or volume completely (every part / every entry): `{:ok,
  state, change}` or `{:error, :unknown_datacube}`; `:unchanged` when it was
  already complete.
  """
  @spec grant(t(), kind(), non_neg_integer()) :: {:ok, t(), change()} | :unchanged | {:error, :unknown_datacube}
  def grant(state, kind, id) do
    case known(kind, id) do
      nil ->
        {:error, :unknown_datacube}

      row ->
        case add(state, kind, id, full_word(kind, row), nil) do
          {_state, nil} -> :unchanged
          {state, change} -> {:ok, state, change}
        end
    end
  end

  # The bits of a complete datacube / volume.
  defp full_word(:datacube, %{datacubeTypeEnum: 1, unlockCount: n}) when n > 0, do: (1 <<< n) - 1
  defp full_word(:datacube, _row), do: @full_progress
  defp full_word(:volume, %{datacubes: ids}) when ids != [], do: (1 <<< length(ids)) - 1
  defp full_word(:volume, _row), do: @full_progress

  @doc "Forget a datacube or volume: `{:ok, state}` or `{:error, :not_found}`."
  @spec revoke(t(), kind(), non_neg_integer()) :: {:ok, t()} | {:error, :not_found}
  def revoke(state, kind, id) do
    if Map.has_key?(state, {kind, id}), do: {:ok, Map.delete(state, {kind, id})}, else: {:error, :not_found}
  end

  # ---------------------------------------------------------------------------
  # Complete / counts
  # ---------------------------------------------------------------------------

  @doc "Is a datacube / volume with this progress complete (as the client counts it)?"
  @spec complete?(kind(), non_neg_integer(), non_neg_integer()) :: boolean()
  def complete?(:datacube, id, progress) do
    case Lore.datacube(id) do
      %{datacubeTypeEnum: 1, unlockCount: n} when n > 0 -> popcount(progress) >= n
      %{} -> progress != 0
      nil -> false
    end
  end

  def complete?(:volume, id, progress) do
    case Lore.volume(id) do
      %{datacubes: ids} when ids != [] -> popcount(progress) >= length(ids)
      _ -> progress != 0
    end
  end

  @doc "The datacube ids of a volume's entries that are unlocked (bit `i` is entry `i`)."
  @spec unlocked_entries(non_neg_integer(), non_neg_integer()) :: [non_neg_integer()]
  def unlocked_entries(volume_id, progress) do
    case Lore.volume(volume_id) do
      %{datacubes: ids} ->
        for {id, i} <- Enum.with_index(ids), (progress &&& 1 <<< i) != 0, do: id

      nil ->
        []
    end
  end

  @doc """
  What the character has unlocked in a map zone, as the client's zone
  completion counts it: `%{datacube: n, tale: n, journal: n}` for the rows
  the faction sees (`faction_enum` 1 Exile / 2 Dominion).

    * a datacube / tale counts when complete;
    * a journal counts one per unlocked entry (the Datacube rows of type 2
      that belong to the zone).
  """
  @spec zone_counts(t(), non_neg_integer(), 0..2) :: %{datacube: non_neg_integer(), tale: non_neg_integer(), journal: non_neg_integer()}
  def zone_counts(state, map_zone_id, faction_enum) do
    in_zone = Map.new(Lore.datacubes_in_zone(map_zone_id), &{&1.id, &1})

    {datacube, tale} =
      Enum.reduce(state, {0, 0}, fn
        {{:datacube, id}, progress}, {d, t} ->
          case Map.get(in_zone, id) do
            %{datacubeTypeEnum: type} = row when type in [0, 1] ->
              if Lore.for_faction?(row, faction_enum) and complete?(:datacube, id, progress),
                do: if(type == 0, do: {d + 1, t}, else: {d, t + 1}),
                else: {d, t}

            _ ->
              {d, t}
          end

        _other, acc ->
          acc
      end)

    journal =
      Enum.reduce(state, 0, fn
        {{:volume, id}, progress}, n ->
          n +
            Enum.count(unlocked_entries(id, progress), fn entry ->
              case Map.get(in_zone, entry) do
                %{} = row -> Lore.for_faction?(row, faction_enum)
                nil -> false
              end
            end)

        _other, n ->
          n
      end)

    %{datacube: datacube, tale: tale, journal: journal}
  end

  @doc "Counts of what is unlocked, for the portal: `%{datacubes: n, tales: n, volumes: n, complete_volumes: n}`."
  @spec totals(t()) :: map()
  def totals(state) do
    datacubes = for {{:datacube, id}, p} <- state, do: {id, p}
    volumes = for {{:volume, id}, p} <- state, do: {id, p}

    %{
      datacubes: Enum.count(datacubes, fn {id, p} -> complete?(:datacube, id, p) and type_of(id) == 0 end),
      tales: Enum.count(datacubes, fn {id, p} -> complete?(:datacube, id, p) and type_of(id) == 1 end),
      volumes: length(volumes),
      complete_volumes: Enum.count(volumes, fn {id, p} -> complete?(:volume, id, p) end)
    }
  end

  defp type_of(id), do: with(%{datacubeTypeEnum: t} <- Lore.datacube(id), do: t)

  # ---------------------------------------------------------------------------
  # Packets
  # ---------------------------------------------------------------------------

  @doc "ServerDatacubeUpdateList for the whole state (login)."
  @spec list_packet(t()) :: struct()
  def list_packet(state) do
    %BezgelorProtocol.Packets.World.Lore.DatacubeList{
      datacubes: for({{:datacube, id}, p} <- Enum.sort(state), do: %{datacube_id: id, progress: p}),
      volumes: for({{:volume, id}, p} <- Enum.sort(state), do: %{datacube_id: id, progress: p})
    }
  end

  @doc "ServerDatacubeUpdate / ServerDatacubeVolumeUpdate for one change."
  @spec update_packet(change()) :: struct()
  def update_packet(%{kind: :datacube, id: id, progress: p}),
    do: %BezgelorProtocol.Packets.World.Lore.Datacube{datacube_id: id, progress: p}

  def update_packet(%{kind: :volume, id: id, progress: p}),
    do: %BezgelorProtocol.Packets.World.Lore.DatacubeVolume{datacube_id: id, progress: p}

  defp popcount(0), do: 0
  defp popcount(n), do: (n &&& 1) + popcount(n >>> 1)
end
