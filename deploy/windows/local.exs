# Only the local worker invokes this entry point. No distributed Erlang node.
alias BezgelorDb.{Accounts, Authorization, Repo}

%URI{host: "127.0.0.1", port: 55436, path: "/postgres"} =
  URI.parse(System.fetch_env!("DATABASE_URL"))

false = Node.alive?()
true = :rc4 in :crypto.supports(:ciphers)

case System.fetch_env!("LOCAL_OPERATION") do
  "setup" ->
    :ok = BezgelorDb.Release.migrate()
    :ok = BezgelorDb.Release.seed()

  "create_account" ->
    {:ok, _} = Application.ensure_all_started(:bezgelor_db)
    email = System.fetch_env!("LOCAL_EMAIL")
    password = System.fetch_env!("LOCAL_PASSWORD")
    true = String.length(password) in 10..Accounts.max_password_length()

    # Never let a missing marker file promote a second player.
    {:ok, :created} =
      Repo.transaction(fn ->
        false = Repo.exists?(BezgelorDb.Schema.Account)
        {:ok, account} = Accounts.create_account(email, password)
        role = Authorization.get_role_by_name("Super Admin")
        {:ok, _} = Authorization.assign_role(account, role)
        :created
      end)

  "start" ->
    defmodule OfflineMail do
      use Swoosh.Adapter, required_config: []
      def deliver(_email, _config), do: {:error, :offline}
    end

    Application.put_env(:bezgelor_portal, BezgelorPortal.Mailer, adapter: OfflineMail)
    endpoint = BezgelorPortalWeb.Endpoint
    config = Application.fetch_env!(:bezgelor_portal, endpoint)
    url = [host: "127.0.0.1", port: 4000, scheme: "http"]
    Application.put_env(:bezgelor_portal, endpoint, Keyword.put(config, :url, url))

    for app <- [:bezgelor_portal, :bezgelor_api] do
      {:ok, _} = Application.ensure_all_started(app)
    end

    report = BezgelorApi.Health.report()

    for service <- [:auth, :realm, :world] do
      %{status: "up"} = Map.fetch!(report.listeners, service)
    end

    200 = BezgelorApi.Health.http_status(report)
    File.write!("beam.ready", System.pid())

    Stream.interval(250)
    |> Enum.find(fn _ -> File.exists?("shutdown") end)
end

System.stop(0)
Process.sleep(:infinity)
