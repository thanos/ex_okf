defmodule ExOKF.Diagnostic do
  @moduledoc """
  A single validation or parse diagnostic.

  Severities follow OKF's permissive consumption model: warnings never
  invalidate a bundle; only `:error` diagnostics make a bundle non-conformant.

  ## Fields

  | Field | Type | Description |
  |-------|------|-------------|
  | `severity` | `t:severity/0` | `:error`, `:warning`, or `:info`. |
  | `code` | `atom()` | Machine-readable code, e.g. `:broken_internal_link`, `:missing_type`. |
  | `message` | `String.t()` | Human-readable explanation. |
  | `path` | `String.t() \\| nil` | Bundle-relative file path when applicable, e.g. `"tables/customers.md"`. |
  | `meta` | `map()` | Extra structured context (target id, field name, underlying reason, …). |

  ## Examples

      %ExOKF.Diagnostic{
        severity: :warning,
        code: :broken_internal_link,
        message: "broken internal link to tables/legacy",
        path: "tables/customers.md",
        meta: %{concept_id: "tables/legacy", target: "/tables/legacy.md"}
      }

      %ExOKF.Diagnostic{
        severity: :error,
        code: :missing_type,
        message: "missing required type field",
        path: "metrics/revenue.md",
        meta: %{}
      }
  """

  @typedoc """
  Diagnostic severity.

  * `:error` — conformance failure (missing type, unparseable frontmatter, …)
  * `:warning` — soft guidance (broken links, missing recommended fields, …)
  * `:info` — informational notes that never affect conformance
  """
  @type severity :: :error | :warning | :info

  @typedoc """
  A single diagnostic entry.

  See the module documentation for field meanings and examples.
  """
  @type t :: %__MODULE__{
          severity: severity(),
          code: atom(),
          message: String.t(),
          path: String.t() | nil,
          meta: map()
        }

  @enforce_keys [:severity, :code, :message]
  defstruct severity: :error, code: nil, message: "", path: nil, meta: %{}

  @doc """
  Formats a diagnostic as a human-readable line.

  ## Parameters

    * `diagnostic` (`t:t/0`) — entry to format

  ## Examples

      iex> ExOKF.Diagnostic.format(%ExOKF.Diagnostic{
      ...>   severity: :warning,
      ...>   code: :broken_internal_link,
      ...>   message: "broken internal link",
      ...>   path: "a.md"
      ...> })
      "warning: broken internal link (a.md)"
  """
  @spec format(t()) :: String.t()
  def format(%__MODULE__{} = d) do
    location = if d.path, do: " (#{d.path})", else: ""
    "#{d.severity}: #{d.message}#{location}"
  end
end

defmodule ExOKF.Diagnostics do
  @moduledoc """
  A collection of `ExOKF.Diagnostic` entries with aggregation helpers.

  ## Fields

  | Field | Type | Description |
  |-------|------|-------------|
  | `entries` | `[ExOKF.Diagnostic.t()]` | Ordered list of diagnostics. |

  ## Example

      %ExOKF.Diagnostics{
        entries: [
          %ExOKF.Diagnostic{severity: :error, code: :missing_type, message: "missing required type field", path: "x.md"},
          %ExOKF.Diagnostic{severity: :warning, code: :broken_internal_link, message: "broken internal link", path: "y.md"}
        ]
      }
  """

  alias ExOKF.Diagnostic

  @typedoc """
  A diagnostics collection.

  See the module documentation for the `entries` field.
  """
  @type t :: %__MODULE__{entries: [Diagnostic.t()]}

  defstruct entries: []

  @doc """
  Creates an empty diagnostics collection.

  ## Examples

      iex> ExOKF.Diagnostics.new()
      %ExOKF.Diagnostics{entries: []}
  """
  @spec new() :: t()
  def new, do: %__MODULE__{}

  @doc """
  Creates a diagnostics collection from a list of entries.

  ## Parameters

    * `entries` (`[ExOKF.Diagnostic.t()]`) — initial diagnostics

  ## Examples

      iex> d = %ExOKF.Diagnostic{severity: :info, code: :note, message: "hi"}
      iex> ExOKF.Diagnostics.new([d]).entries
      [d]
  """
  @spec new([Diagnostic.t()]) :: t()
  def new(entries) when is_list(entries), do: %__MODULE__{entries: entries}

  @doc """
  Appends a single diagnostic.

  ## Parameters

    * `diags` (`t:t/0`) — existing collection
    * `entry` (`ExOKF.Diagnostic.t()`) — diagnostic to append

  ## Examples

      iex> d = %ExOKF.Diagnostic{severity: :warning, code: :w, message: "warn"}
      iex> ExOKF.Diagnostics.add(ExOKF.Diagnostics.new(), d).entries
      [d]
  """
  @spec add(t(), Diagnostic.t()) :: t()
  def add(%__MODULE__{} = diags, %Diagnostic{} = entry) do
    %{diags | entries: diags.entries ++ [entry]}
  end

  @doc """
  Appends many diagnostics from another collection or a list.

  ## Parameters

    * `left` (`t:t/0`) — existing collection
    * `right` (`t:t/0 \\| [ExOKF.Diagnostic.t()]`) — diagnostics to append

  ## Examples

      iex> a = %ExOKF.Diagnostic{severity: :info, code: :a, message: "a"}
      iex> b = %ExOKF.Diagnostic{severity: :info, code: :b, message: "b"}
      iex> result = ExOKF.Diagnostics.concat(ExOKF.Diagnostics.new([a]), [b])
      iex> Enum.map(result.entries, & &1.code)
      [:a, :b]
  """
  @spec concat(t(), t() | [Diagnostic.t()]) :: t()
  def concat(%__MODULE__{} = left, %__MODULE__{entries: entries}) do
    %{left | entries: left.entries ++ entries}
  end

  def concat(%__MODULE__{} = left, entries) when is_list(entries) do
    %{left | entries: left.entries ++ entries}
  end

  @doc """
  Returns `true` when any `:error` diagnostic is present.

  ## Parameters

    * `diags` (`t:t/0`) — collection to inspect

  ## Examples

      iex> ExOKF.Diagnostics.errors?(ExOKF.Diagnostics.new())
      false

      iex> d = %ExOKF.Diagnostic{severity: :error, code: :e, message: "e"}
      iex> ExOKF.Diagnostics.errors?(ExOKF.Diagnostics.new([d]))
      true
  """
  @spec errors?(t()) :: boolean()
  def errors?(%__MODULE__{entries: entries}) do
    Enum.any?(entries, &(&1.severity == :error))
  end

  @doc """
  Returns diagnostics of the given severity.

  ## Parameters

    * `diags` (`t:t/0`) — collection to filter
    * `severity` (`ExOKF.Diagnostic.severity()`) — `:error`, `:warning`, or `:info`

  ## Examples

      iex> w = %ExOKF.Diagnostic{severity: :warning, code: :w, message: "w"}
      iex> e = %ExOKF.Diagnostic{severity: :error, code: :e, message: "e"}
      iex> ExOKF.Diagnostics.by_severity(ExOKF.Diagnostics.new([w, e]), :warning)
      [w]
  """
  @spec by_severity(t(), Diagnostic.severity()) :: [Diagnostic.t()]
  def by_severity(%__MODULE__{entries: entries}, severity) do
    Enum.filter(entries, &(&1.severity == severity))
  end

  @doc """
  Counts diagnostics by severity.

  ## Parameters

    * `diags` (`t:t/0`) — collection to summarize

  ## Examples

      iex> w = %ExOKF.Diagnostic{severity: :warning, code: :w, message: "w"}
      iex> ExOKF.Diagnostics.counts(ExOKF.Diagnostics.new([w]))
      %{error: 0, warning: 1, info: 0}
  """
  @spec counts(t()) :: %{
          error: non_neg_integer(),
          warning: non_neg_integer(),
          info: non_neg_integer()
        }
  def counts(%__MODULE__{entries: entries}) do
    Enum.reduce(entries, %{error: 0, warning: 0, info: 0}, fn d, acc ->
      Map.update!(acc, d.severity, &(&1 + 1))
    end)
  end

  @doc """
  Formats all diagnostics, one per line.

  ## Parameters

    * `diags` (`t:t/0`) — collection to format

  ## Examples

      iex> d = %ExOKF.Diagnostic{severity: :error, code: :e, message: "boom", path: "x.md"}
      iex> ExOKF.Diagnostics.format(ExOKF.Diagnostics.new([d]))
      "error: boom (x.md)"
  """
  @spec format(t()) :: String.t()
  def format(%__MODULE__{entries: entries}) do
    Enum.map_join(entries, "\n", &Diagnostic.format/1)
  end
end
