# Run by the packaged release with a new, throwaway database and no client tables.
:ok = BezgelorDb.Release.migrate()
:ok = BezgelorDb.Release.seed()

for app <- [:bezgelor_portal, :bezgelor_api] do
  {:ok, _} = Application.ensure_all_started(app)
end

false = Node.alive?()
report = BezgelorApi.Health.report()
IO.inspect(Map.take(report, [:status, :listeners, :database]), label: "Local health")

for service <- [:auth, :realm, :world] do
  %{status: "up"} = Map.fetch!(report.listeners, service)
end

200 = BezgelorApi.Health.http_status(report)
IO.puts("Local services ready")
File.write!("ready", System.pid())

# Leave time for the parent to inspect the actual sockets, then exit through OTP.
Enum.reduce_while(1..120, nil, fn _, _ ->
  if File.exists?("shutdown") do
    {:halt, :ok}
  else
    Process.sleep(500)
    {:cont, nil}
  end
end) == :ok || raise "Timed out waiting for the socket check"

System.stop(0)
Process.sleep(:infinity)
