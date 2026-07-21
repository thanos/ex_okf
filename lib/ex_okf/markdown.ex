defmodule ExOKF.Markdown do
  @moduledoc false

  alias ExOKF.{Link, Path}

  @link_re ~r/!?\[([^\]]*)\]\(([^)\s]+)(?:\s+"[^"]*")?\)/

  @doc "Extracts markdown links from a body relative to a source path."
  @spec extract_links(String.t(), String.t()) :: [Link.t()]
  def extract_links(body, source_rel_path) when is_binary(body) do
    @link_re
    |> Regex.scan(body)
    |> Enum.reject(fn [full | _] -> String.starts_with?(full, "!") end)
    |> Enum.map(fn [_full, text, target] ->
      classify_link(text, target, source_rel_path)
    end)
  end

  @doc "Parses index.md bullet entries of the form `* [Title](url) - description`."
  @spec parse_index_entries(String.t()) :: [ExOKF.Index.entry()]
  def parse_index_entries(body) do
    body
    |> String.split(~r/\r?\n/)
    |> Enum.flat_map(fn line ->
      case Regex.run(~r/^\s*[-*]\s+\[([^\]]+)\]\(([^)]+)\)(?:\s*[-–—:]\s*(.+))?$/, line) do
        [_, text, target, description] ->
          [%{text: text, target: target, description: String.trim(description)}]

        [_, text, target] ->
          [%{text: text, target: target, description: nil}]

        _ ->
          []
      end
    end)
  end

  @doc "Parses log.md date-grouped entries."
  @spec parse_log_entries(String.t()) :: [ExOKF.Log.entry()]
  def parse_log_entries(body) do
    lines = String.split(body, ~r/\r?\n/)

    {entries, _current} =
      Enum.reduce(lines, {[], nil}, fn line, {acc, current_date} ->
        cond do
          match = Regex.run(~r/^##\s+(\d{4}-\d{2}-\d{2})\s*$/, line) ->
            [_, date] = match
            {acc, date}

          current_date && Regex.match?(~r/^\s*[-*]\s+/, line) ->
            text = String.replace_prefix(String.trim(line), "- ", "")
            text = String.replace_prefix(text, "* ", "")
            {[%{date: current_date, text: text} | acc], current_date}

          true ->
            {acc, current_date}
        end
      end)

    Enum.reverse(entries)
  end

  defp classify_link(text, target, source_rel_path) do
    cond do
      String.starts_with?(target, "#") ->
        %Link{text: text, target: target, kind: :anchor, source_path: source_rel_path}

      Path.external?(target) ->
        %Link{text: text, target: target, kind: :external, source_path: source_rel_path}

      concept_id = Path.resolve_internal_target(source_rel_path, target) ->
        %Link{
          text: text,
          target: target,
          kind: :internal,
          concept_id: concept_id,
          source_path: source_rel_path
        }

      true ->
        %Link{text: text, target: target, kind: :other, source_path: source_rel_path}
    end
  end
end
