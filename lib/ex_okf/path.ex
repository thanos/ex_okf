defmodule ExOKF.Path do
  @moduledoc false

  @doc "Converts a bundle-relative `.md` path into a concept id."
  @spec concept_id(String.t()) :: String.t()
  def concept_id(rel_path) do
    rel_path
    |> normalize()
    |> String.replace_suffix(".md", "")
  end

  @doc "Converts a concept id into a bundle-relative `.md` path."
  @spec concept_path(String.t()) :: String.t()
  def concept_path(id), do: normalize(id) <> ".md"

  @doc "Normalizes path separators and strips leading `./`."
  @spec normalize(String.t()) :: String.t()
  def normalize(path) when is_binary(path) do
    path
    |> String.replace("\\", "/")
    |> String.trim_leading("./")
    |> String.trim_leading("/")
  end

  @doc "True for reserved OKF filenames."
  @spec reserved_name?(String.t()) :: boolean()
  def reserved_name?(name) when is_binary(name) do
    basename = Path.basename(name)
    basename in ["index.md", "log.md"]
  end

  @doc """
  Resolves a markdown link target relative to a source file into a concept id,
  or returns `nil` for non-concept / external targets.
  """
  @spec resolve_internal_target(String.t(), String.t()) :: String.t() | nil
  def resolve_internal_target(source_rel_path, target) do
    target = String.trim(target)

    cond do
      target == "" ->
        nil

      String.starts_with?(target, "#") ->
        nil

      external?(target) ->
        nil

      true ->
        {path, _fragment} = split_fragment(target)

        # Directory links (trailing slash) are index navigation, not concept edges
        if String.ends_with?(path, "/") do
          nil
        else
          resolved =
            if String.starts_with?(path, "/") do
              normalize(path)
            else
              source_dir = Path.dirname(source_rel_path)

              source_dir
              |> Path.join(path)
              |> Path.expand("/")
              |> Path.relative_to("/")
              |> normalize()
            end

          cond do
            String.ends_with?(resolved, ".md") ->
              concept_id(resolved)

            Path.extname(resolved) == "" ->
              concept_id(resolved <> ".md")

            true ->
              nil
          end
        end
    end
  end

  @doc "True when the URL is an absolute external reference."
  @spec external?(String.t()) :: boolean()
  def external?(target) do
    String.match?(target, ~r/^[a-z][a-z0-9+.-]*:/i)
  end

  defp split_fragment(target) do
    case String.split(target, "#", parts: 2) do
      [path] -> {path, nil}
      [path, frag] -> {path, frag}
    end
  end
end
