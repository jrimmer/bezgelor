defmodule BezgelorDb.Guilds do
  @moduledoc """
  Persistence for guilds, circles, communities, war parties and arena teams
  (NexusForever `guild*` tables, see the migration `CreateGuilds`).

  The rules live in `BezgelorWorld.Guild.*`; this module reads and writes, with
  two helpers the world needs to be crash-safe:

    * `apply_ops/1` runs a list of state changes in **one transaction**, so a
      change that touches several rows (a rank change and its log line, a
      disband) happens completely or not at all;
    * `create/1` inserts a new guild with its data, ranks and first member in
      one transaction and takes the registration fee from the founder in the
      same transaction.

  Bank state (money, items, a member's withdrawals today) is changed under a
  row lock (`lock_guild/1`, `lock_member/2`) by `BezgelorWorld.Guild.Bank`.
  """

  import Ecto.Query

  alias BezgelorDb.Repo

  alias BezgelorDb.Schema.{
    Character,
    Guild,
    GuildAchievement,
    GuildBankItem,
    GuildData,
    GuildEvent,
    GuildMember,
    GuildPerk,
    GuildRank
  }

  @type id :: integer()

  # How many lines of each log are kept per guild (the oldest are pruned).
  @log_cap 200

  ## Loading

  @doc "Every living guild with its data, ranks, members and perks."
  @spec load_all() :: [Guild.t()]
  def load_all do
    from(g in Guild, where: is_nil(g.deleted_at), order_by: g.id)
    |> Repo.all()
    |> Repo.preload([:data, :ranks, :members, :perks, :achievements])
  end

  @doc "A guild (living or disbanded) with everything preloaded."
  @spec get(id()) :: Guild.t() | nil
  def get(id) do
    case Repo.get(Guild, id) do
      nil -> nil
      guild -> Repo.preload(guild, [:data, :ranks, :members, :perks, :achievements])
    end
  end

  @doc "The living guild of this type and name (case-insensitive)."
  @spec get_by_name(integer(), String.t()) :: Guild.t() | nil
  def get_by_name(type, name) do
    lower = String.downcase(name)

    Repo.one(
      from g in Guild,
        where: g.type == ^type and fragment("lower(?)", g.name) == ^lower and is_nil(g.deleted_at)
    )
  end

  @doc """
  Guilds for the admin portal: living ones by default (`include_deleted: true`
  for all), filtered by `:search` (name contains), `:type`; `:limit` rows.
  Each row carries its `member_count`.
  """
  @spec list(keyword()) :: [map()]
  def list(opts \\ []) do
    search = opts[:search] |> to_string() |> String.trim() |> String.downcase()

    query =
      from g in Guild,
        left_join: m in GuildMember,
        on: m.guild_id == g.id,
        group_by: g.id,
        order_by: [desc: g.id],
        limit: ^Keyword.get(opts, :limit, 100),
        select: %{
          id: g.id,
          type: g.type,
          name: coalesce(g.name, g.original_name),
          leader_id: g.leader_id,
          flags: g.flags,
          deleted_at: g.deleted_at,
          inserted_at: g.inserted_at,
          member_count: count(m.character_id)
        }

    query = if opts[:include_deleted], do: query, else: where(query, [g], is_nil(g.deleted_at))
    query = if opts[:type], do: where(query, [g], g.type == ^opts[:type]), else: query

    query =
      if search != "",
        do:
          where(
            query,
            [g],
            like(fragment("lower(coalesce(?, ?))", g.name, g.original_name), ^"%#{escape_like(search)}%")
          ),
        else: query

    Repo.all(query)
  end

  defp escape_like(text), do: String.replace(text, ~r/([\\%_])/, "\\\\\\1")

  @doc "The guilds a character is a member of: `[%{guild_id, type, name, rank, note, joined_at}]`."
  @spec memberships(integer()) :: [map()]
  def memberships(character_id) do
    Repo.all(
      from m in GuildMember,
        join: g in Guild,
        on: g.id == m.guild_id,
        where: m.character_id == ^character_id and is_nil(g.deleted_at),
        order_by: g.id,
        select: %{
          guild_id: g.id,
          type: g.type,
          name: g.name,
          rank: m.rank,
          note: m.note,
          joined_at: m.joined_at,
          leader: g.leader_id == m.character_id
        }
    )
  end

  @doc "How many living guilds a character leads (deleting such a character is refused)."
  @spec led_count(integer()) :: non_neg_integer()
  def led_count(character_id) do
    Repo.aggregate(
      from(g in Guild, where: g.leader_id == ^character_id and is_nil(g.deleted_at)),
      :count
    )
  end

  ## Creating

  @doc """
  Create a guild: the `guilds` row, its data, its ranks and the founder as the
  rank 0 member, in one transaction. `attrs`:

    * `:type`, `:name`, `:flags`, `:leader_id`
    * `:data` - attributes of `GuildData` (holomark parts, tab names, ...)
    * `:ranks` - `[%{index, name, permissions, bank_permissions, money_withdrawal_limit,
      repair_limit}]`
    * `:fee` - credits taken from the leader's purse in the same transaction

  Returns `{:ok, guild}` (preloaded), `{:error, :name_taken}`,
  `{:error, :insufficient_funds}` or `{:error, changeset}`.
  """
  @spec create(map()) :: {:ok, Guild.t()} | {:error, term()}
  def create(attrs) do
    result =
      Repo.transaction(fn ->
        fee = Map.get(attrs, :fee, 0)

        if fee > 0 do
          case BezgelorDb.Mail.adjust_credits(attrs.leader_id, -fee) do
            {:ok, _} -> :ok
            {:error, :insufficient_funds} -> Repo.rollback(:insufficient_funds)
          end
        end

        guild =
          %Guild{}
          |> Guild.changeset(Map.take(attrs, [:type, :name, :flags, :leader_id]))
          |> Repo.insert()
          |> case do
            {:ok, guild} -> guild
            {:error, %{errors: [{_, {_, opts}} | _]} = cs} -> rollback_changeset(cs, opts)
          end

        {:ok, _} =
          %GuildData{}
          |> GuildData.changeset(Map.put(Map.get(attrs, :data, %{}), :guild_id, guild.id))
          |> Repo.insert()

        for rank <- Map.get(attrs, :ranks, []) do
          {:ok, _} =
            %GuildRank{}
            |> GuildRank.changeset(Map.put(rank, :guild_id, guild.id))
            |> Repo.insert()
        end

        {:ok, _} =
          %GuildMember{}
          |> GuildMember.changeset(%{
            guild_id: guild.id,
            character_id: attrs.leader_id,
            rank: 0,
            joined_at: DateTime.utc_now()
          })
          |> Repo.insert()

        guild.id
      end)

    case result do
      {:ok, id} -> {:ok, get(id)}
      {:error, _} = error -> error
    end
  end

  defp rollback_changeset(%Ecto.Changeset{} = cs, opts) do
    if Keyword.get(opts, :constraint) == :unique, do: Repo.rollback(:name_taken), else: Repo.rollback(cs)
  end

  ## Applying changes

  @doc """
  Apply state changes in one transaction. Operations:

    * `{:guild, id, attrs}` - update the `guilds` row
    * `{:data, id, attrs}` - update the `guild_data` row
    * `{:rank, id, index, attrs}` - insert or update a rank
    * `{:delete_rank, id, index}`
    * `{:member, id, character_id, attrs}` - insert or update a member
    * `{:delete_member, id, character_id}`
    * `{:event, id, attrs}` - add a log line (`:type`, `:character_id`, `:item_id`,
      `:amount`, `:extra`, `:at`) and prune the log
    * `{:delete_event, id, event_id}`
    * `{:perk, id, perk_id, attrs}` - insert or update a perk
    * `{:affiliation, character_id, guild_id | nil}`
    * `{:achievement, id, achievement_id, attrs}`
    * `{:disband, id}` - soft delete: the name and leader move to the
      `original_*` columns, the members go, the rest is kept for the record

    * `{:spend_influence, id, amount}` - take influence; the transaction fails
      (`:insufficient_influence`) when the guild has less
    * `{:add_influence, id, amount, cap}` - add influence up to `cap`

  Returns `{:ok, results}` (one per operation: the inserted row for `:event`)
  or `{:error, reason}`; nothing is changed on an error.
  """
  @spec apply_ops([tuple()]) :: {:ok, [term()]} | {:error, term()}
  def apply_ops(ops) do
    Repo.transaction(fn -> Enum.map(ops, &apply_op/1) end)
  rescue
    error -> {:error, error}
  end

  defp apply_op({:guild, id, attrs}) do
    from(g in Guild, where: g.id == ^id) |> Repo.update_all(set: Map.to_list(attrs))
    touch(id)
  end

  defp apply_op({:data, id, attrs}) do
    from(d in GuildData, where: d.guild_id == ^id) |> Repo.update_all(set: Map.to_list(attrs))
  end

  defp apply_op({:rank, id, index, attrs}) do
    attrs = Map.merge(attrs, %{guild_id: id, index: index})

    case Repo.get_by(GuildRank, guild_id: id, index: index) do
      nil -> %GuildRank{} |> GuildRank.changeset(attrs) |> Repo.insert!()
      rank -> rank |> GuildRank.changeset(attrs) |> Repo.update!()
    end
  end

  defp apply_op({:delete_rank, id, index}) do
    from(r in GuildRank, where: r.guild_id == ^id and r.index == ^index) |> Repo.delete_all()
  end

  defp apply_op({:member, id, cid, attrs}) do
    attrs = Map.merge(attrs, %{guild_id: id, character_id: cid})

    case Repo.get_by(GuildMember, guild_id: id, character_id: cid) do
      nil ->
        attrs = Map.put_new(attrs, :joined_at, DateTime.utc_now())
        %GuildMember{} |> GuildMember.changeset(attrs) |> Repo.insert!()

      member ->
        member |> GuildMember.changeset(attrs) |> Repo.update!()
    end
  end

  defp apply_op({:delete_member, id, cid}) do
    from(m in GuildMember, where: m.guild_id == ^id and m.character_id == ^cid) |> Repo.delete_all()
    from(c in Character, where: c.id == ^cid and c.guild_affiliation == ^id) |> Repo.update_all(set: [guild_affiliation: nil])
  end

  defp apply_op({:event, id, attrs}) do
    attrs = attrs |> Map.put(:guild_id, id) |> Map.put_new(:at, DateTime.utc_now())
    event = %GuildEvent{} |> GuildEvent.changeset(attrs) |> Repo.insert!()
    prune_log(id, event.type)
    event
  end

  defp apply_op({:delete_event, id, event_id}) do
    from(e in GuildEvent, where: e.guild_id == ^id and e.id == ^event_id) |> Repo.delete_all()
  end

  defp apply_op({:perk, id, perk_id, attrs}) do
    attrs = Map.merge(attrs, %{guild_id: id, perk_id: perk_id})

    case Repo.get_by(GuildPerk, guild_id: id, perk_id: perk_id) do
      nil -> %GuildPerk{} |> GuildPerk.changeset(Map.put_new(attrs, :unlocked_at, DateTime.utc_now())) |> Repo.insert!()
      perk -> perk |> GuildPerk.changeset(attrs) |> Repo.update!()
    end
  end

  defp apply_op({:affiliation, cid, guild_id}) do
    from(c in Character, where: c.id == ^cid) |> Repo.update_all(set: [guild_affiliation: guild_id])
  end

  defp apply_op({:achievement, id, achievement_id, attrs}) do
    attrs = Map.merge(attrs, %{guild_id: id, achievement_id: achievement_id})

    case Repo.get_by(GuildAchievement, guild_id: id, achievement_id: achievement_id) do
      nil -> %GuildAchievement{} |> GuildAchievement.changeset(attrs) |> Repo.insert!()
      row -> row |> GuildAchievement.changeset(attrs) |> Repo.update!()
    end
  end

  defp apply_op({:spend_influence, id, amount}) do
    case spend_influence(id, amount) do
      {:ok, _} -> :ok
      {:error, :insufficient} -> Repo.rollback(:insufficient_influence)
    end
  end

  defp apply_op({:add_influence, id, amount, cap}) do
    add_influence(id, amount, cap)
  end

  defp apply_op({:disband, id}) do
    guild = Repo.get!(Guild, id)

    guild
    |> Ecto.Changeset.change(%{
      deleted_at: DateTime.utc_now(),
      original_name: guild.name,
      name: nil,
      original_leader_id: guild.leader_id,
      leader_id: nil
    })
    |> Repo.update!()

    from(m in GuildMember, where: m.guild_id == ^id) |> Repo.delete_all()
    from(c in Character, where: c.guild_affiliation == ^id) |> Repo.update_all(set: [guild_affiliation: nil])
  end

  defp touch(id) do
    from(g in Guild, where: g.id == ^id)
    |> Repo.update_all(set: [updated_at: DateTime.utc_now()])
  end

  # Keep the newest `@log_cap` lines of one log (a type is one log, except that
  # a bank tab's deposits and withdrawals are one log: type `100000 + 1000 * tab + 0|1`).
  defp prune_log(guild_id, type) do
    {low, high} = log_range(type)

    ids =
      from(e in GuildEvent,
        where: e.guild_id == ^guild_id and e.type >= ^low and e.type <= ^high,
        order_by: [desc: e.id],
        offset: ^@log_cap,
        select: e.id
      )
      |> Repo.all()

    if ids != [], do: Repo.delete_all(from e in GuildEvent, where: e.id in ^ids)
    :ok
  end

  @doc """
  The range of event types that make up the log `type` belongs to: guild news
  (0-6), money (1000-1001), repairs (2000), or one bank tab.
  """
  @spec log_range(integer()) :: {integer(), integer()}
  def log_range(type) when type >= 100_000 do
    base = type - rem(type - 100_000, 1000)
    {base, base + 1}
  end

  def log_range(type) when type in 1000..1001, do: {1000, 1001}
  def log_range(type) when type in 2000..2001, do: {2000, 2001}
  def log_range(type) when type in 0..6, do: {0, 6}
  def log_range(type), do: {type, type}

  ## Logs

  @doc "A log (newest first): `kind` is `:news`, `:money`, `:repair` or `{:tab, index}`."
  @spec events(id(), :news | :money | :repair | {:tab, integer()}, pos_integer()) :: [GuildEvent.t()]
  def events(guild_id, kind, limit \\ @log_cap) do
    {low, high} = kind_range(kind)

    Repo.all(
      from e in GuildEvent,
        where: e.guild_id == ^guild_id and e.type >= ^low and e.type <= ^high,
        order_by: [desc: e.id],
        limit: ^limit
    )
  end

  defp kind_range(:news), do: {0, 6}
  defp kind_range(:money), do: {1000, 1001}
  defp kind_range(:repair), do: {2000, 2001}
  defp kind_range({:tab, tab}), do: log_range(100_000 + 1000 * tab)

  @doc "Add one line to a log; returns the row (to tell the clients)."
  @spec add_event(id(), map()) :: GuildEvent.t()
  def add_event(guild_id, attrs) do
    Repo.transaction(fn -> apply_op({:event, guild_id, attrs}) end) |> elem(1)
  end

  ## Achievements

  @doc "A guild's achievement rows."
  @spec achievements(id()) :: [GuildAchievement.t()]
  def achievements(guild_id), do: Repo.all(from a in GuildAchievement, where: a.guild_id == ^guild_id)

  ## Bank

  @doc "Lock the guild's data row for the rest of the transaction and return it."
  @spec lock_data(id()) :: GuildData.t() | nil
  def lock_data(guild_id) do
    Repo.one(from d in GuildData, where: d.guild_id == ^guild_id, lock: "FOR UPDATE")
  end

  @doc "Lock a member's row for the rest of the transaction and return it."
  @spec lock_member(id(), integer()) :: GuildMember.t() | nil
  def lock_member(guild_id, character_id) do
    Repo.one(
      from m in GuildMember,
        where: m.guild_id == ^guild_id and m.character_id == ^character_id,
        lock: "FOR UPDATE"
    )
  end

  @doc "A member row (not locked)."
  @spec get_member(id(), integer()) :: GuildMember.t() | nil
  def get_member(guild_id, character_id), do: Repo.get_by(GuildMember, guild_id: guild_id, character_id: character_id)

  @doc "The ids of the perks a guild has unlocked."
  @spec perk_ids(id()) :: [integer()]
  def perk_ids(guild_id), do: Repo.all(from p in GuildPerk, where: p.guild_id == ^guild_id, select: p.perk_id)

  @doc "Does the guild's bank hold nothing (no credits, no items)?"
  @spec bank_empty?(id()) :: boolean()
  def bank_empty?(guild_id) do
    money = Repo.one(from d in GuildData, where: d.guild_id == ^guild_id, select: d.money) || 0
    money == 0 and not Repo.exists?(from i in GuildBankItem, where: i.guild_id == ^guild_id)
  end

  @doc "A rank row."
  @spec get_rank(id(), integer()) :: GuildRank.t() | nil
  def get_rank(guild_id, index), do: Repo.get_by(GuildRank, guild_id: guild_id, index: index)

  @doc "The items of a bank tab, by slot."
  @spec bank_items(id(), integer()) :: [GuildBankItem.t()]
  def bank_items(guild_id, tab) do
    Repo.all(from i in GuildBankItem, where: i.guild_id == ^guild_id and i.tab == ^tab, order_by: i.slot)
  end

  @doc "All of a guild's bank items."
  @spec all_bank_items(id()) :: [GuildBankItem.t()]
  def all_bank_items(guild_id) do
    Repo.all(from i in GuildBankItem, where: i.guild_id == ^guild_id, order_by: [i.tab, i.slot])
  end

  @doc "A bank item by id, locked for the rest of the transaction."
  @spec lock_bank_item(id(), integer()) :: GuildBankItem.t() | nil
  def lock_bank_item(guild_id, item_id) do
    Repo.one(from i in GuildBankItem, where: i.guild_id == ^guild_id and i.id == ^item_id, lock: "FOR UPDATE")
  end

  @doc "The bank item in a slot, locked for the rest of the transaction."
  @spec lock_bank_slot(id(), integer(), integer()) :: GuildBankItem.t() | nil
  def lock_bank_slot(guild_id, tab, slot) do
    Repo.one(
      from i in GuildBankItem,
        where: i.guild_id == ^guild_id and i.tab == ^tab and i.slot == ^slot,
        lock: "FOR UPDATE"
    )
  end

  @doc "The lowest free slot of a tab below `slots`, or `nil` when it is full."
  @spec first_free_slot(id(), integer(), pos_integer()) :: integer() | nil
  def first_free_slot(guild_id, tab, slots) do
    used = Repo.all(from i in GuildBankItem, where: i.guild_id == ^guild_id and i.tab == ^tab, select: i.slot)
    Enum.find(0..(slots - 1)//1, &(&1 not in used))
  end

  @doc "Insert a bank item."
  @spec insert_bank_item(map()) :: {:ok, GuildBankItem.t()} | {:error, Ecto.Changeset.t()}
  def insert_bank_item(attrs), do: %GuildBankItem{} |> GuildBankItem.changeset(attrs) |> Repo.insert()

  @doc "Update a bank item."
  @spec update_bank_item(GuildBankItem.t(), map()) :: {:ok, GuildBankItem.t()} | {:error, Ecto.Changeset.t()}
  def update_bank_item(item, attrs), do: item |> GuildBankItem.changeset(attrs) |> Repo.update()

  @doc "Delete a bank item."
  @spec delete_bank_item(GuildBankItem.t()) :: :ok
  def delete_bank_item(item) do
    Repo.delete!(item)
    :ok
  end

  @doc "Change the guild's bank money by `delta` under the row lock; `{:error, :insufficient}` below zero."
  @spec adjust_money(id(), integer()) :: {:ok, integer()} | {:error, :insufficient}
  def adjust_money(guild_id, delta) do
    {n, rows} =
      from(d in GuildData, where: d.guild_id == ^guild_id and d.money + ^delta >= 0, select: d.money)
      |> Repo.update_all(inc: [money: delta])

    if n == 1, do: {:ok, hd(rows)}, else: {:error, :insufficient}
  end

  @doc "Change a war party's War Coins by `delta` under the row lock; `{:error, :insufficient}` below zero."
  @spec adjust_war_coins(id(), integer()) :: {:ok, integer()} | {:error, :insufficient}
  def adjust_war_coins(guild_id, delta) do
    {n, rows} =
      from(d in GuildData, where: d.guild_id == ^guild_id and d.war_coins + ^delta >= 0, select: d.war_coins)
      |> Repo.update_all(inc: [war_coins: delta])

    if n == 1, do: {:ok, hd(rows)}, else: {:error, :insufficient}
  end

  @doc "Add influence (capped at `cap`) and return the new amount."
  @spec add_influence(id(), integer(), integer()) :: {:ok, integer()} | {:error, :not_found}
  def add_influence(guild_id, amount, cap) do
    result =
      from(d in GuildData,
        where: d.guild_id == ^guild_id,
        update: [set: [influence: fragment("LEAST(?, ?)", d.influence + ^amount, ^cap)]],
        select: d.influence
      )
      |> Repo.update_all([])

    case result do
      {1, [value]} -> {:ok, value}
      _ -> {:error, :not_found}
    end
  end

  @doc "Spend influence atomically; `{:error, :insufficient}` when there is not enough."
  @spec spend_influence(id(), integer()) :: {:ok, integer()} | {:error, :insufficient}
  def spend_influence(guild_id, amount) do
    {n, rows} =
      from(d in GuildData, where: d.guild_id == ^guild_id and d.influence >= ^amount, select: d.influence)
      |> Repo.update_all(inc: [influence: -amount])

    if n == 1, do: {:ok, hd(rows)}, else: {:error, :insufficient}
  end

  ## Players

  @doc "The guild affiliation of a character (the nameplate guild), or `nil`."
  @spec affiliation(integer()) :: integer() | nil
  def affiliation(character_id) do
    Repo.one(from c in Character, where: c.id == ^character_id, select: c.guild_affiliation)
  end

  @doc "The bank item in a slot (not locked)."
  @spec bank_item_at(id(), integer(), integer()) :: GuildBankItem.t() | nil
  def bank_item_at(guild_id, tab, slot),
    do: Repo.one(from i in GuildBankItem, where: i.guild_id == ^guild_id and i.tab == ^tab and i.slot == ^slot)

  @doc "Add a log line inside the current transaction and prune the log."
  @spec insert_event(id(), map()) :: GuildEvent.t()
  def insert_event(guild_id, attrs), do: apply_op({:event, guild_id, attrs})

  @doc "Update a member's row (inside a transaction)."
  @spec save_member(id(), integer(), map()) :: :ok
  def save_member(guild_id, character_id, attrs) do
    apply_op({:member, guild_id, character_id, attrs})
    :ok
  end

  @doc "Abort the current transaction with `reason`."
  @spec rollback(term()) :: no_return()
  def rollback(reason), do: Repo.rollback(reason)

  @doc "A transaction wrapper for the bank."
  @spec transaction((-> any())) :: {:ok, any()} | {:error, any()}
  def transaction(fun), do: Repo.transaction(fun)
end
