defmodule BezgelorProtocol.Handler.RealmSelectHandler do
  @moduledoc """
  Handler for ClientRealmSelect packets.

  Called when the player selects a realm from the realm list dialog.

  ## Packet Structure

  ```
  realm_id : uint32 - ID of the selected realm
  ```

  ## Behavior

  1. If same realm selected → ignore (client crashes otherwise)
  2. If target realm offline → ignore with warning
  3. If target realm online → generate new session key, send ServerNewRealm

  On a test world (`BezgelorProtocol.Handoff.client?/0`) the live realm is the exception: its
  key can only come from live, so live issues it (`BezgelorProtocol.Handoff.Entry.return/1`)
  and the player goes back exactly as after any switch.
  """

  @behaviour BezgelorProtocol.Handler

  alias BezgelorProtocol.PacketReader
  alias BezgelorProtocol.PacketWriter
  alias BezgelorProtocol.Packets.World.ServerNewRealm
  alias BezgelorDb.Accounts
  alias BezgelorDb.Realms
  alias BezgelorProtocol.Handoff

  require Logger

  @impl true
  def handle(payload, state) do
    # Read the realm ID from the packet
    reader = PacketReader.new(payload)

    case PacketReader.read_uint32(reader) do
      {:ok, realm_id, _reader} ->
        handle_realm_select(realm_id, state)

      {:error, reason} ->
        Logger.warning("RealmSelectHandler: failed to read realm_id - #{inspect(reason)}")
        {:ok, state}
    end
  end

  defp handle_realm_select(realm_id, state) do
    current_realm_id = BezgelorCore.Realm.id()

    if realm_id == current_realm_id do
      # Same realm selected (or clicked back) - ignore per NexusForever:
      # "clicking back or selecting the current realm also triggers this packet,
      # client crashes if we don't ignore it"
      Logger.debug("RealmSelectHandler: same realm selected (#{realm_id}), ignoring")
      {:ok, state}
    else
      # Different realm selected - look up from database
      case Realms.get_realm(realm_id) do
        nil ->
          Logger.warning("RealmSelectHandler: realm #{realm_id} not found in database")
          {:ok, state}

        realm ->
          handle_realm_transfer(realm, state)
      end
    end
  end

  defp handle_realm_transfer(realm, state) do
    if realm.online do
      account_id = get_in(state.session_data, [:account_id])

      if Handoff.home_realm?(realm.id) do
        return_to_live(realm, account_id, state)
      else
        # A fresh session key for the target realm, stored in the form the world checks.
        case issue_session_key(account_id) do
          {:ok, session_key} ->
            send_new_realm(realm, session_key, state)

          {:error, reason} ->
            Logger.error("RealmSelectHandler: failed to update session key - #{inspect(reason)}")
            {:ok, state}
        end
      end
    else
      Logger.warning("RealmSelectHandler: realm '#{realm.name}' (#{realm.id}) is offline")
      {:ok, state}
    end
  end

  # A test world sends the player back to live: live issues the key (handoff `return`).
  defp return_to_live(realm, account_id, state) do
    case Handoff.Entry.return(account_id) do
      {:ok, live_realm, session_key} ->
        send_new_realm(live_realm, session_key, state)

      {:error, reason} ->
        Logger.warning(
          "RealmSelectHandler: return to '#{realm.name}' (#{realm.id}) refused for account " <>
            "#{account_id}: #{inspect(reason)}"
        )

        {:ok, state}
    end
  end

  defp issue_session_key(nil), do: {:error, :no_account}

  defp issue_session_key(account_id) do
    case Accounts.get_by_id(account_id) do
      nil -> {:error, :account_not_found}
      account -> Accounts.issue_session_key(account)
    end
  end

  defp send_new_realm(realm, session_key, state) do
    Logger.info(
      "RealmSelectHandler: sending transfer to realm '#{realm.name}' (#{realm.id}) " <>
        "at #{realm.address}:#{realm.port}"
    )

    # Build ServerNewRealm packet
    packet = ServerNewRealm.from_realm(realm, session_key)

    # Encode and send
    writer = PacketWriter.new()
    {:ok, writer} = ServerNewRealm.write(packet, writer)
    data = PacketWriter.to_binary(writer)

    {:reply_world_encrypted, :server_new_realm, data, state}
  end
end
