defmodule ExOKF.Validator do
  @moduledoc """
  Validates an OKF bundle against the v0.1 conformance criteria (OKF §9).

  Returns rich diagnostics. Warnings (broken links, missing recommended
  fields, etc.) never cause rejection — only `:error` diagnostics mark a
  bundle as non-conformant.
  """

  alias ExOKF.{
    Bundle,
    Concept,
    Diagnostic,
    Diagnostics,
    Index,
    Link,
    Log
  }

  @recommended ~w(title description resource tags timestamp)a

  @doc """
  Validates `bundle`, returning `{status, diagnostics}`.

  `status` is `:ok` when there are no error-severity diagnostics, otherwise
  `:error`. Warnings alone still yield `:ok`.

  ## Parameters

    * `bundle` (`ExOKF.Bundle.t()`) — loaded OKF bundle

  ## Returns

    * `{:ok, ExOKF.Diagnostics.t()}` — conformant (warnings allowed)
    * `{:error, ExOKF.Diagnostics.t()}` — one or more `:error` diagnostics

  ## Examples

      iex> bundle = ExOKF.TestSupport.sample_bundle()
      iex> {:ok, diags} = ExOKF.Validator.validate(bundle)
      iex> ExOKF.Diagnostics.errors?(diags)
      false
  """
  @spec validate(Bundle.t()) :: {:ok | :error, Diagnostics.t()}
  def validate(%Bundle{} = bundle) do
    diags =
      Diagnostics.new()
      |> Diagnostics.concat(bundle.diagnostics)
      |> Diagnostics.concat(validate_concepts(bundle))
      |> Diagnostics.concat(validate_links(bundle))
      |> Diagnostics.concat(validate_indexes(bundle))
      |> Diagnostics.concat(validate_logs(bundle))

    if Diagnostics.errors?(diags), do: {:error, diags}, else: {:ok, diags}
  end

  @doc """
  Returns `true` when the bundle has no error-severity diagnostics.

  Equivalent to `match?({:ok, _}, validate(bundle))`.

  ## Parameters

    * `bundle` (`ExOKF.Bundle.t()`) — loaded OKF bundle

  ## Examples

      iex> ExOKF.Validator.conformant?(ExOKF.TestSupport.minimal_bundle())
      true
  """
  @spec conformant?(Bundle.t()) :: boolean()
  def conformant?(%Bundle{} = bundle) do
    match?({:ok, _}, validate(bundle))
  end

  defp validate_concepts(%Bundle{concepts: concepts}) do
    Enum.flat_map(concepts, fn {_id, concept} -> concept_diagnostics(concept) end)
  end

  defp concept_diagnostics(%Concept{} = c) do
    errors =
      cond do
        is_nil(c.type) or c.type == "" ->
          [
            %Diagnostic{
              severity: :error,
              code: :missing_type,
              message: "missing required type field",
              path: c.path
            }
          ]

        not is_binary(c.type) ->
          [
            %Diagnostic{
              severity: :error,
              code: :invalid_type,
              message: "type field must be a non-empty string",
              path: c.path
            }
          ]

        true ->
          []
      end

    warnings =
      @recommended
      |> Enum.reject(&recommended_present?(c, &1))
      |> Enum.map(fn field ->
        %Diagnostic{
          severity: :warning,
          code: :missing_recommended_field,
          message: "missing recommended field: #{field}",
          path: c.path,
          meta: %{field: field}
        }
      end)

    timestamp_warnings =
      case c.timestamp do
        nil ->
          []

        ts ->
          if valid_timestamp?(ts) do
            []
          else
            [
              %Diagnostic{
                severity: :warning,
                code: :invalid_timestamp,
                message: "timestamp is not valid ISO 8601: #{inspect(ts)}",
                path: c.path
              }
            ]
          end
      end

    errors ++ warnings ++ timestamp_warnings
  end

  defp recommended_present?(%Concept{} = c, :title), do: present?(c.title)
  defp recommended_present?(%Concept{} = c, :description), do: present?(c.description)
  defp recommended_present?(%Concept{} = c, :resource), do: present?(c.resource)
  defp recommended_present?(%Concept{} = c, :tags), do: c.tags != []
  defp recommended_present?(%Concept{} = c, :timestamp), do: present?(c.timestamp)

  defp present?(nil), do: false
  defp present?(""), do: false
  defp present?(_), do: true

  defp valid_timestamp?(ts) when is_binary(ts) do
    match?({:ok, _, _}, DateTime.from_iso8601(ts)) or
      match?({:ok, _}, Date.from_iso8601(ts))
  end

  defp valid_timestamp?(_), do: false

  defp validate_links(%Bundle{} = bundle) do
    bundle
    |> Bundle.concepts()
    |> Enum.flat_map(fn concept ->
      concept.links
      |> Enum.filter(&Link.internal?/1)
      |> Enum.reject(&Bundle.has_concept?(bundle, &1.concept_id))
      |> Enum.map(fn link ->
        %Diagnostic{
          severity: :warning,
          code: :broken_internal_link,
          message: "broken internal link to #{link.concept_id}",
          path: concept.path,
          meta: %{target: link.target, concept_id: link.concept_id, text: link.text}
        }
      end)
    end)
  end

  defp validate_indexes(%Bundle{indexes: indexes}) do
    Enum.flat_map(indexes, fn {_path, index} -> index_diagnostics(index) end)
  end

  defp index_diagnostics(%Index{} = index) do
    nested_fm =
      if not Index.root?(index) and not is_nil(index.frontmatter) do
        [
          %Diagnostic{
            severity: :error,
            code: :nested_index_frontmatter,
            message: "nested index.md must not contain frontmatter",
            path: index.path
          }
        ]
      else
        []
      end

    empty_body =
      if String.trim(index.body) == "" do
        [
          %Diagnostic{
            severity: :warning,
            code: :empty_index,
            message: "index.md has an empty body",
            path: index.path
          }
        ]
      else
        []
      end

    nested_fm ++ empty_body
  end

  defp validate_logs(%Bundle{logs: logs}) do
    Enum.flat_map(logs, fn {_path, log} -> log_diagnostics(log) end)
  end

  defp log_diagnostics(%Log{} = log) do
    bad_dates =
      log.body
      |> String.split(~r/\r?\n/)
      |> Enum.flat_map(fn line ->
        case Regex.run(~r/^##\s+(.+)$/, line) do
          [_, heading] ->
            heading = String.trim(heading)

            if Regex.match?(~r/^\d{4}-\d{2}-\d{2}$/, heading) do
              []
            else
              [
                %Diagnostic{
                  severity: :warning,
                  code: :invalid_log_date_heading,
                  message: "log date heading must be YYYY-MM-DD, got: #{inspect(heading)}",
                  path: log.path
                }
              ]
            end

          _ ->
            []
        end
      end)

    dates = Enum.map(log.entries, & &1.date) |> Enum.uniq()

    order_warning =
      if dates == Enum.sort(dates, :desc) do
        []
      else
        [
          %Diagnostic{
            severity: :warning,
            code: :log_not_newest_first,
            message: "log.md date sections should be newest first",
            path: log.path
          }
        ]
      end

    bad_dates ++ order_warning
  end
end
