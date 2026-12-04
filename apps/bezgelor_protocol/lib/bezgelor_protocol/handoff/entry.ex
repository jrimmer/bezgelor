defmodule BezgelorProtocol.Handoff.Entry do
  @moduledoc """
  The test world's two crossings (`BezgelorProtocol.Handoff`), used only when `client?/0`:

    * **in** (`redeem/1`, from `BezgelorProtocol.Handler.WorldAuthHandler`): a player sent here
      by live's Change Realm presents a session key this world does not know. Live spends it
      (`redeem`) and answers with the account's identity and standing; the account is copied
      into this world's database with live's id (`BezgelorDb.Accounts.upsert_handoff_account/1`),
      the key is stored here as any session key, and live's return ticket is kept in memory.
    * **out** (`return/1`, from `BezgelorProtocol.Handler.RealmSelectHandler`): the player picks
      live's realm on this world's Change Realm. Live checks the ticket and the standing and
      issues a fresh live session key, which goes to the client in `ServerNewRealm` exactly as
      live's own switch does.

  Nothing is ever written to live: identity and bans pass one way.
  """

  alias BezgelorDb.Accounts
  alias BezgelorDb.Schema.Realm
  alias BezgelorProtocol.Handoff.Client

  require Logger

  @tickets :bezgelor_handoff_tickets

  @doc """
  Creates the in-memory table of return tickets (by account id). Called once by the world
  application, which owns it, when the node is a test world.
  """
  @spec init_tickets() :: :ok
  def init_tickets do
    if :ets.whereis(@tickets) == :undefined do
      :ets.new(@tickets, [:named_table, :public, :set, read_concurrency: true])
    end

    :ok
  end

  @doc """
  Takes a player from live: `email`, the raw 16-byte `session_key` and `account_id` as the
  client sent them in `ClientHelloRealm`. Returns the local account, or an error the world
  auth handler logs and refuses with.
  """
  @spec redeem(%{email: String.t(), session_key: binary(), account_id: non_neg_integer()}) ::
          {:ok, BezgelorDb.Schema.Account.t()} | {:error, atom() | tuple()}
  def redeem(%{email: email, session_key: raw_key, account_id: account_id})
      when is_binary(email) and is_binary(raw_key) and is_integer(account_id) do
    key_hex = Accounts.encode_session_key(raw_key)

    case Client.redeem(email, key_hex, account_id) do
      {:ok, 200,
       %{
         "account" => %{"id" => ^account_id, "email" => live_email} = account,
         "return_ticket" => ticket
       }}
      when is_binary(live_email) and is_binary(ticket) ->
        admit(account_id, live_email, account["email_verified"] == true, key_hex, ticket)

      {:ok, 200, body} ->
        Logger.warning(
          "[Handoff] redeem: unexpected answer for account #{account_id}: #{inspect(Map.keys(body))}"
        )

        {:error, :handoff_bad_answer}

      {:ok, 403, %{"standing" => "banned"}} ->
        {:error, :account_banned}

      {:ok, 403, %{"standing" => "suspended"} = body} ->
        {:error, {:account_suspended, body["days"]}}

      {:ok, 404, _} ->
        {:error, :invalid_session}

      {:ok, 410, _} ->
        {:error, :account_deleted}

      {:ok, status, _} ->
        Logger.warning("[Handoff] redeem: live answered #{status} for account #{account_id}")
        {:error, {:handoff_status, status}}

      {:error, reason} ->
        Logger.warning("[Handoff] redeem: live unreachable: #{inspect(reason)}")
        {:error, :handoff_unavailable}
    end
  end

  defp admit(account_id, email, verified?, key_hex, ticket) do
    with {:ok, account} <-
           Accounts.upsert_handoff_account(%{
             id: account_id,
             email: email,
             email_verified: verified?
           }),
         # A ban set on this test world (local, gone at the next wipe) holds here too.
         :ok <- Accounts.check_suspension(account),
         {:ok, account} <- Accounts.update_session_key(account, key_hex) do
      :ets.insert(@tickets, {account_id, ticket})
      Logger.info("[Handoff] account #{account_id} entered from live")
      {:ok, account}
    end
  end

  @doc """
  Sends a player back to live: returns live's realm (a `BezgelorDb.Schema.Realm` built from
  live's answer, for `ServerNewRealm`) and the raw 16-byte live session key.
  """
  @spec return(non_neg_integer() | nil) :: {:ok, Realm.t(), binary()} | {:error, term()}
  def return(nil), do: {:error, :no_account}

  def return(account_id) do
    with {:ok, ticket} <- ticket(account_id) do
      case Client.return(account_id, ticket) do
        {:ok, 200, %{"session_key" => hex, "realm" => realm}}
        when is_binary(hex) and is_map(realm) ->
          with {:ok, <<_::binary-size(16)>> = raw} <- Base.decode16(hex, case: :mixed),
               {:ok, realm} <- realm_struct(realm) do
            Logger.info("[Handoff] account #{account_id} returns to live")
            {:ok, realm, raw}
          else
            _ -> {:error, :handoff_bad_answer}
          end

        {:ok, status, body} ->
          {:error, {:handoff_status, status, body["standing"] || body["error"]}}

        {:error, reason} ->
          {:error, {:handoff_unavailable, reason}}
      end
    end
  end

  defp ticket(account_id) do
    case :ets.whereis(@tickets) != :undefined and :ets.lookup(@tickets, account_id) do
      [{^account_id, ticket}] -> {:ok, ticket}
      _ -> {:error, :no_return_ticket}
    end
  end

  @doc false
  # The realm in live's answers (`hello`, `return`) as a realm row (not stored).
  @spec realm_struct(map()) :: {:ok, Realm.t()} | {:error, :bad_realm}
  def realm_struct(%{"id" => id, "name" => name, "address" => address, "port" => port} = realm)
      when is_integer(id) and is_binary(name) and is_binary(address) and is_integer(port) do
    {:ok,
     %Realm{
       id: id,
       name: name,
       address: address,
       port: port,
       flags: if(is_integer(realm["flags"]), do: realm["flags"], else: 0),
       type: if(realm["type"] == "pvp", do: :pvp, else: :pve),
       note_text_id: 0,
       online: true
     }}
  end

  def realm_struct(_), do: {:error, :bad_realm}
end
