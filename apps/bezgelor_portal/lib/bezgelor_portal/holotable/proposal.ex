defmodule BezgelorPortal.Holotable.Proposal do
  @moduledoc """
  Taking a finished draft to a pull request on GitHub. The portal holds no GitHub
  credential: it links to GitHub's own new-file page, filled in, and the
  person's account makes the branch and pull request.
  """

  alias BezgelorData.Holotable
  alias BezgelorPortal.Holotable.Draft

  @directory "apps/bezgelor_data/priv/data/instances/holotable"

  @doc "The repository path of a draft's file."
  def path(draft, date \\ Date.utc_today()),
    do: "#{@directory}/#{draft["instance"]}/#{Draft.file_name(draft, date)}"

  @doc """
  The new-file link for a draft: `%{url, path, filled}`. `filled` is false when
  the file is too long for a link, and the person pastes it in.
  """
  @spec link(map(), Date.t()) :: %{url: String.t(), path: String.t(), filled: boolean()}
  def link(draft, date \\ Date.utc_today()) do
    %{"repository" => repository, "branch" => branch, "link_bytes" => limit} =
      Holotable.settings()["github"]

    path = path(draft, date)
    base = "https://github.com/#{repository}/new/#{branch}?"
    filled = base <> URI.encode_query([filename: path, value: Draft.encode(draft)], :rfc3986)

    if byte_size(filled) <= limit,
      do: %{url: filled, path: path, filled: true},
      else: %{
        url: base <> URI.encode_query([filename: path], :rfc3986),
        path: path,
        filled: false
      }
  end
end
