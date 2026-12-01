defmodule Mix.Tasks.Bezgelor.Holotable.Check do
  @shortdoc "Check Holotable change files and print what they would change"

  @moduledoc """
  Checks Holotable change files (`docs/design/holotable.md`) and prints, for
  each good one, the Markdown summary a reviewer reads.

      mix bezgelor.holotable.check                 # every committed file
      mix bezgelor.holotable.check one.json two.json

  Fails when any file would not be applied in full. A committed file is checked
  against its instance with the committed files before it applied; a file given
  by path that is not committed, against all of them.
  """
  use Mix.Task

  alias BezgelorData.{Holotable, Instances}

  @impl true
  def run(args) do
    Mix.Task.run("app.config")
    # The output is the summary; the data app's loading messages are not.
    Logger.configure(level: :warning)
    {:ok, _} = Application.ensure_all_started(:bezgelor_data)

    paths = if args == [], do: Holotable.files(), else: args

    failed =
      Enum.reject(paths, fn path ->
        case check(path) do
          {:ok, summary} ->
            Mix.shell().info(summary)
            true

          {:error, problems} ->
            Mix.shell().error("#{path}:\n" <> Enum.map_join(problems, "\n", &"  * #{&1}"))
            false
        end
      end)

    Mix.shell().info(
      "#{length(paths) - length(failed)} of #{length(paths)} change files are good."
    )

    if failed != [], do: Mix.raise("#{length(failed)} change file(s) failed the check")
  end

  @doc "One file's summary, or what is wrong with it."
  @spec check(String.t()) :: {:ok, String.t()} | {:error, [String.t()]}
  def check(path) do
    with {:ok, text} <- File.read(path),
         {:ok, doc} <- Holotable.decode(text) do
      instance = base(doc["instance"], Path.expand(path))

      case Holotable.problems(doc, instance) ++ misplaced(doc, path) do
        [] -> {:ok, Holotable.summary(doc, instance)}
        problems -> {:error, problems}
      end
    else
      {:error, reason} when is_atom(reason) ->
        {:error, ["cannot be read: #{:file.format_error(reason)}"]}

      {:error, reason} ->
        {:error, [reason]}
    end
  end

  # The instance as the server would hold it just before this file.
  defp base(slug, path) do
    case Instances.source(slug) do
      nil ->
        nil

      instance ->
        committed = Holotable.files(slug) |> Enum.map(&Path.expand/1)

        before =
          if path in committed, do: Enum.take_while(committed, &(&1 != path)), else: committed

        Enum.reduce(before, instance, fn file, instance ->
          with {:ok, text} <- File.read(file),
               {:ok, doc} <- Holotable.decode(text) do
            instance |> Holotable.apply_document(doc, Path.basename(file)) |> elem(0)
          else
            _ -> instance
          end
        end)
    end
  end

  # A file under the committed directory must sit in its instance's folder.
  defp misplaced(%{"instance" => slug}, path) do
    expanded = Path.expand(path)

    if String.starts_with?(expanded, Path.expand(Holotable.dir()) <> "/") and
         Path.basename(Path.dirname(expanded)) != slug,
       do: ["it is in the wrong folder: #{slug} files go in holotable/#{slug}/"],
       else: []
  end

  defp misplaced(_, _), do: []
end
