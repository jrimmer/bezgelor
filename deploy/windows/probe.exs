# Run by the packaged release with a new, throwaway database and no client tables.
alias BezgelorDb.{Accounts, Authorization, Characters}

password = System.fetch_env!("PROOF_PASSWORD")
email = "smoke@example.org"
%URI{host: "127.0.0.1", port: 55436, path: "/postgres"} =
  URI.parse(System.fetch_env!("DATABASE_URL"))

unless :rc4 in :crypto.supports(:ciphers) do
  raise "Missing Windows OpenSSL provider for the WildStar login protocol"
end

:ok = BezgelorDb.Release.migrate()
:ok = BezgelorDb.Release.seed()

for app <- [:bezgelor_portal, :bezgelor_api] do
  {:ok, _} = Application.ensure_all_started(app)
end

false = Node.alive?()

# No client tables in CI. Create the same fixture as CharactersTest through the DB context.
if System.fetch_env!("PROOF_BOOT") == "1" do
  nil = Accounts.get_by_email(email)
  {:ok, account} = Accounts.create_account(email, password)
  :ok = BezgelorDb.Release.grant_role(email, "Super Admin")

  {:ok, _} =
    Characters.create_character(account.id, %{
      realm_id: 1,
      name: "TestHero",
      sex: 0,
      race: 1,
      class: 0,
      faction_id: 166,
      world_id: 1,
      world_zone_id: 1
    })
end

{:ok, verified} = BezgelorPortal.Auth.authenticate(email, password)
true = Enum.any?(Authorization.get_account_roles(verified), &(&1.name == "Super Admin"))
[%{name: "TestHero"}] = Characters.list_characters(verified.id)
IO.puts("Verified account, admin role and character")

report = BezgelorApi.Health.report()
IO.inspect(Map.take(report, [:status, :listeners, :database]), label: "Local health")

for service <- [:auth, :realm, :world] do
  %{status: "up"} = Map.fetch!(report.listeners, service)
end

200 = BezgelorApi.Health.http_status(report)
IO.puts("Local services ready")
File.write!("ready", System.pid())

# Leave time for the parent to inspect the actual sockets, then exit through OTP.
Enum.reduce_while(1..300, nil, fn _, _ ->
  if File.exists?("shutdown") do
    {:halt, :ok}
  else
    Process.sleep(500)
    {:cont, nil}
  end
end) == :ok || raise "Timed out waiting for the socket check"

System.stop(0)
Process.sleep(:infinity)
