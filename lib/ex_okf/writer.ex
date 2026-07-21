defmodule ExOKF.Writer do
  @moduledoc """
  Lossless writer for OKF bundles.

  Preserves unknown frontmatter keys via `ExOKF.Concept.frontmatter_map/1` and
  writes reserved index/log documents from their stored bodies.
  """

  alias ExOKF.{Bundle, Concept, Frontmatter, Index, Log}

  @doc """
  Writes a bundle to `destination`.

  Creates the directory tree as needed. Concepts, indexes, and logs are
  written under their relative paths.

  ## Parameters

    * `bundle` (`ExOKF.Bundle.t()`) — in-memory bundle to persist
    * `destination` (`String.t()`) — output directory path

  ## Returns

    * `:ok` — all files written
    * `{:error, term()}` — filesystem error from `File.mkdir_p/1` or `File.write/2`

  ## Examples

      iex> bundle = ExOKF.TestSupport.minimal_bundle()
      iex> dest = Path.join(System.tmp_dir!(), "ex_okf_doc_write_" <> Integer.to_string(:erlang.phash2(make_ref())))
      iex> ExOKF.Writer.write(bundle, dest)
      :ok
      iex> File.exists?(Path.join(dest, "hello.md"))
      true
  """
  @spec write(Bundle.t(), String.t()) :: :ok | {:error, term()}
  def write(%Bundle{} = bundle, destination) do
    dest = Path.expand(destination)

    with :ok <- File.mkdir_p(dest),
         :ok <- write_concepts(bundle, dest),
         :ok <- write_indexes(bundle, dest) do
      write_logs(bundle, dest)
    end
  end

  @doc """
  Serializes a single concept to an OKF markdown document string.

  ## Parameters

    * `concept` (`ExOKF.Concept.t()`) — concept to serialize

  ## Returns

  A UTF-8 string with YAML frontmatter fences and the markdown body.

  ## Examples

      iex> c = %ExOKF.Concept{id: "x", path: "x.md", type: "Metric", title: "X", body: "hi\\n"}
      iex> doc = ExOKF.Writer.dump_concept(c)
      iex> String.starts_with?(doc, "---\\n") and String.contains?(doc, "type: Metric")
      true
  """
  @spec dump_concept(Concept.t()) :: String.t()
  def dump_concept(%Concept{} = concept) do
    Frontmatter.dump(Concept.frontmatter_map(concept), concept.body)
  end

  @doc """
  Serializes an index document to markdown.

  When `frontmatter` is present (root `okf_version` declaration), it is
  written as a YAML fence; otherwise only `body` is emitted.

  ## Parameters

    * `index` (`ExOKF.Index.t()`) — index to serialize

  ## Examples

      iex> ExOKF.Writer.dump_index(%ExOKF.Index{path: "index.md", directory: "", body: "# Hi\\n"})
      "# Hi\\n"
  """
  @spec dump_index(Index.t()) :: String.t()
  def dump_index(%Index{frontmatter: nil, body: body}) do
    ensure_newline(body)
  end

  def dump_index(%Index{frontmatter: fm, body: body}) when is_map(fm) do
    Frontmatter.dump(fm, body)
  end

  @doc """
  Serializes a log document to markdown.

  ## Parameters

    * `log` (`ExOKF.Log.t()`) — log to serialize

  ## Examples

      iex> ExOKF.Writer.dump_log(%ExOKF.Log{path: "log.md", directory: "", body: "# Log\\n"})
      "# Log\\n"
  """
  @spec dump_log(Log.t()) :: String.t()
  def dump_log(%Log{body: body}), do: ensure_newline(body)

  defp write_concepts(%Bundle{concepts: concepts}, dest) do
    Enum.reduce_while(concepts, :ok, fn {_id, concept}, :ok ->
      abs = Path.join(dest, concept.path)

      case write_file(abs, dump_concept(concept)) do
        :ok -> {:cont, :ok}
        {:error, _} = err -> {:halt, err}
      end
    end)
  end

  defp write_indexes(%Bundle{indexes: indexes}, dest) do
    Enum.reduce_while(indexes, :ok, fn {_path, index}, :ok ->
      abs = Path.join(dest, index.path)

      case write_file(abs, dump_index(index)) do
        :ok -> {:cont, :ok}
        {:error, _} = err -> {:halt, err}
      end
    end)
  end

  defp write_logs(%Bundle{logs: logs}, dest) do
    Enum.reduce_while(logs, :ok, fn {_path, log}, :ok ->
      abs = Path.join(dest, log.path)

      case write_file(abs, dump_log(log)) do
        :ok -> {:cont, :ok}
        {:error, _} = err -> {:halt, err}
      end
    end)
  end

  defp write_file(abs, content) do
    with :ok <- File.mkdir_p(Path.dirname(abs)) do
      File.write(abs, content)
    end
  end

  defp ensure_newline(""), do: ""
  defp ensure_newline(text), do: String.trim_trailing(text) <> "\n"
end
