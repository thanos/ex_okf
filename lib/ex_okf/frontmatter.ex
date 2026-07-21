defmodule ExOKF.Frontmatter do
  @moduledoc false

  @doc """
  Splits a markdown document into `{frontmatter_map | nil, body, raw_yaml | nil}`.

  Returns `{:ok, result}` or `{:error, reason}`.
  """
  @spec parse(String.t()) ::
          {:ok, {map() | nil, String.t(), String.t() | nil}} | {:error, term()}
  def parse(content) when is_binary(content) do
    content = strip_bom(content)

    case String.split(content, ~r/\r?\n/, parts: 2) do
      ["---", rest] ->
        parse_with_frontmatter(rest)

      _ ->
        if String.starts_with?(String.trim_leading(content), "---") do
          trimmed = String.trim_leading(content)

          case String.split(trimmed, ~r/\r?\n/, parts: 2) do
            ["---", rest] -> parse_with_frontmatter(rest)
            _ -> {:ok, {nil, content, nil}}
          end
        else
          {:ok, {nil, content, nil}}
        end
    end
  end

  @doc "Serializes a frontmatter map and body into an OKF document string."
  @spec dump(map() | nil, String.t()) :: String.t()
  def dump(nil, body), do: ensure_trailing_newline(body)

  def dump(frontmatter, body) when is_map(frontmatter) do
    yaml =
      frontmatter
      |> stringify_keys()
      |> Ymlr.document!()
      |> String.trim_leading("---\n")
      |> String.trim()

    body = String.trim_leading(body || "", "\n")

    "---\n#{yaml}\n---\n" <>
      if(body == "", do: "", else: "\n#{ensure_trailing_newline(body)}")
  end

  defp parse_with_frontmatter(rest) do
    case split_closing_fence(rest) do
      {:ok, raw_yaml, body} ->
        case YamlElixir.read_from_string(raw_yaml) do
          {:ok, map} when is_map(map) ->
            {:ok, {map, body, raw_yaml}}

          {:ok, nil} ->
            {:ok, {%{}, body, raw_yaml}}

          {:ok, other} ->
            {:error, {:invalid_frontmatter, other}}

          {:error, reason} ->
            {:error, {:yaml_parse_error, reason}}
        end

      :error ->
        {:error, :unclosed_frontmatter}
    end
  end

  defp split_closing_fence(rest) do
    lines = String.split(rest, ~r/\r?\n/)

    case Enum.find_index(lines, &(&1 == "---")) do
      nil ->
        :error

      idx ->
        raw_yaml = lines |> Enum.take(idx) |> Enum.join("\n")
        body = lines |> Enum.drop(idx + 1) |> Enum.join("\n")
        body = String.trim_leading(body, "\n")
        {:ok, raw_yaml, body}
    end
  end

  defp strip_bom(<<"\uFEFF", rest::binary>>), do: rest
  defp strip_bom(content), do: content

  defp stringify_keys(map) do
    Map.new(map, fn
      {k, v} when is_atom(k) -> {Atom.to_string(k), v}
      {k, v} -> {to_string(k), v}
    end)
  end

  defp ensure_trailing_newline(""), do: ""
  defp ensure_trailing_newline(text), do: String.trim_trailing(text) <> "\n"
end
