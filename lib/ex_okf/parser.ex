defmodule ExOKF.Parser do
  @moduledoc """
  Concurrent filesystem parser for OKF bundles.

  Walks a directory tree, parses markdown files with `Task.async_stream`,
  classifies reserved documents (`index.md`, `log.md`), extracts relative
  links, and builds an `ExOKF.Bundle`.

  Individual file failures become diagnostics rather than aborting the load,
  matching OKF's permissive consumption model.
  """

  alias ExOKF.{
    Bundle,
    Concept,
    Diagnostic,
    Diagnostics,
    Frontmatter,
    Index,
    Log,
    Markdown
  }

  @typedoc """
  Options accepted by `load/2`.

  * `{:max_concurrency, pos_integer()}` — max parallel parse tasks
    (default `System.schedulers_online()`)
  * `{:timeout, timeout()}` — per-task timeout (default `:infinity`)
  * `{:build_graph, boolean()}` — index the link graph after load (default `true`)
  """
  @type option ::
          {:max_concurrency, pos_integer()}
          | {:timeout, timeout()}
          | {:build_graph, boolean()}

  @doc """
  Loads an OKF bundle from the directory at `root`.

  Returns `{:ok, bundle}` even when warnings or per-file parse errors are
  present. Only a non-directory `root` yields `{:error, reason}`.

  ## Parameters

    * `root` (`String.t()`) — path to the bundle directory
    * `opts` (`[t:option/0]`) — load options (see `t:option/0`)

  ## Returns

    * `{:ok, ExOKF.Bundle.t()}` — loaded bundle (may contain diagnostics)
    * `{:error, {:not_a_directory, String.t()}}` — `root` is not a directory

  ## Examples

      iex> {:ok, bundle} = ExOKF.Parser.load(ExOKF.TestSupport.minimal_fixture_path())
      iex> ExOKF.Bundle.has_concept?(bundle, "hello")
      true

      iex> {:ok, bundle} = ExOKF.Parser.load(ExOKF.TestSupport.sample_fixture_path(), build_graph: false)
      iex> bundle.graph
      nil
  """
  @spec load(String.t(), [option()]) :: {:ok, Bundle.t()} | {:error, term()}
  def load(root, opts \\ []) do
    root = Path.expand(root)

    if File.dir?(root) do
      files = list_markdown_files(root)
      max_concurrency = Keyword.get(opts, :max_concurrency, System.schedulers_online())
      timeout = Keyword.get(opts, :timeout, :infinity)

      results =
        files
        |> Task.async_stream(
          fn abs_path ->
            rel = abs_path |> Path.relative_to(root) |> ExOKF.Path.normalize()
            parse_file(abs_path, rel)
          end,
          max_concurrency: max_concurrency,
          timeout: timeout,
          ordered: false,
          zip_input_on_exit: true
        )
        |> Enum.reduce([], fn
          {:ok, result}, acc -> [result | acc]
          {:exit, reason}, acc -> [{:error, :task_exit, nil, reason} | acc]
        end)

      bundle = assemble(root, results)

      bundle =
        if Keyword.get(opts, :build_graph, true) do
          ExOKF.Graph.index(bundle)
        else
          bundle
        end

      {:ok, bundle}
    else
      {:error, {:not_a_directory, root}}
    end
  end

  defp list_markdown_files(root) do
    root
    |> Path.join("**/*.md")
    |> Path.wildcard(match_dot: false)
    |> Enum.filter(&File.regular?/1)
    |> Enum.reject(&ignored_path?(&1, root))
  end

  defp ignored_path?(abs_path, root) do
    rel = Path.relative_to(abs_path, root) |> ExOKF.Path.normalize()
    parts = Path.split(rel)

    Enum.any?(parts, &String.starts_with?(&1, ".")) or
      "_build" in parts or
      "node_modules" in parts
  end

  defp parse_file(abs_path, rel_path) do
    case File.read(abs_path) do
      {:ok, content} ->
        if ExOKF.Path.reserved_name?(rel_path) do
          parse_reserved(rel_path, content)
        else
          parse_concept(rel_path, content)
        end

      {:error, reason} ->
        {:error, :read_failed, rel_path, reason}
    end
  end

  defp parse_concept(rel_path, content) do
    case Frontmatter.parse(content) do
      {:ok, {nil, _body, _raw}} ->
        {:error, :missing_frontmatter, rel_path, nil}

      {:ok, {fm, body, raw}} ->
        links = Markdown.extract_links(body, rel_path)
        concept = Concept.from_parsed(rel_path, fm, body, links, raw)
        {:concept, concept}

      {:error, reason} ->
        {:error, :frontmatter_error, rel_path, reason}
    end
  end

  defp parse_reserved(rel_path, content) do
    basename = Path.basename(rel_path)
    directory = directory_of(rel_path)

    case basename do
      "index.md" ->
        parse_index(rel_path, directory, content)

      "log.md" ->
        parse_log(rel_path, directory, content)
    end
  end

  defp parse_index(rel_path, directory, content) do
    is_root = directory in ["", "."]

    case Frontmatter.parse(content) do
      {:ok, {fm, _body, _raw}} when not is_nil(fm) and not is_root ->
        {:error, :nested_index_frontmatter, rel_path, nil}

      {:ok, {fm, body, raw}} ->
        links = Markdown.extract_links(body, rel_path)
        entries = Markdown.parse_index_entries(body)
        okf_version = fm && (fm["okf_version"] || fm[:okf_version])

        index = %Index{
          path: rel_path,
          directory: directory,
          okf_version: okf_version && to_string(okf_version),
          frontmatter: fm,
          body: body,
          entries: entries,
          links: links,
          raw_frontmatter: raw
        }

        {:index, index}

      {:error, reason} ->
        if match?({:yaml_parse_error, _}, reason) or reason == :unclosed_frontmatter do
          {:error, :index_parse_error, rel_path, reason}
        else
          body = content
          links = Markdown.extract_links(body, rel_path)

          {:index,
           %Index{
             path: rel_path,
             directory: directory,
             body: body,
             entries: Markdown.parse_index_entries(body),
             links: links
           }}
        end
    end
  end

  defp parse_log(rel_path, directory, content) do
    body =
      case Frontmatter.parse(content) do
        {:ok, {nil, body, _}} -> body
        {:ok, {_fm, body, _}} -> body
        {:error, _} -> content
      end

    {:log,
     %Log{
       path: rel_path,
       directory: directory,
       body: body,
       entries: Markdown.parse_log_entries(body)
     }}
  end

  defp assemble(root, results) do
    init = %Bundle{root: root, diagnostics: Diagnostics.new()}

    Enum.reduce(results, init, fn
      {:concept, concept}, bundle ->
        %{bundle | concepts: Map.put(bundle.concepts, concept.id, concept)}

      {:index, index}, bundle ->
        okf_version =
          if Index.root?(index) and index.okf_version,
            do: index.okf_version,
            else: bundle.okf_version

        %{
          bundle
          | indexes: Map.put(bundle.indexes, index.path, index),
            okf_version: okf_version || bundle.okf_version
        }

      {:log, log}, bundle ->
        %{bundle | logs: Map.put(bundle.logs, log.path, log)}

      {:error, code, path, reason}, bundle ->
        diag = error_diagnostic(code, path, reason)
        %{bundle | diagnostics: Diagnostics.add(bundle.diagnostics, diag)}
    end)
  end

  defp error_diagnostic(code, path, reason) do
    message =
      case {code, reason} do
        {:missing_frontmatter, _} ->
          "missing required YAML frontmatter"

        {:frontmatter_error, :unclosed_frontmatter} ->
          "unclosed YAML frontmatter fence"

        {:frontmatter_error, {:yaml_parse_error, r}} ->
          "unparseable YAML frontmatter: #{inspect(r)}"

        {:frontmatter_error, other} ->
          "frontmatter error: #{inspect(other)}"

        {:nested_index_frontmatter, _} ->
          "nested index.md must not contain frontmatter (OKF §6 / §11)"

        {:read_failed, r} ->
          "failed to read file: #{inspect(r)}"

        {:task_exit, r} ->
          "parser task exited: #{inspect(r)}"

        {other, r} ->
          "#{other}: #{inspect(r)}"
      end

    %Diagnostic{
      severity: :error,
      code: code,
      message: message,
      path: path,
      meta: %{reason: reason}
    }
  end

  defp directory_of(rel_path) do
    case Path.dirname(rel_path) do
      "." -> ""
      dir -> ExOKF.Path.normalize(dir)
    end
  end
end
