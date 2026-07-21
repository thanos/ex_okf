defmodule ExOKF.Concept do
  @moduledoc """
  A single OKF concept document (OKF §4).

  The concept ID is the file path within the bundle with the `.md` suffix
  removed (OKF §2). Unknown frontmatter keys are preserved in `meta` for
  lossless round-trips.

  ## Fields

  | Field | Type | Description |
  |-------|------|-------------|
  | `id` | `String.t()` | Stable concept identifier — path without `.md`. Example: `"tables/orders"`. |
  | `path` | `String.t()` | Bundle-relative file path. Example: `"tables/orders.md"`. |
  | `type` | `String.t() \\| nil` | **Required** by OKF. Kind of concept, e.g. `"BigQuery Table"`, `"Playbook"`. Open vocabulary. |
  | `title` | `String.t() \\| nil` | Human-readable display name. Example: `"Customer Orders"`. |
  | `description` | `String.t() \\| nil` | One-line summary for indexes and search snippets. |
  | `resource` | `String.t() \\| nil` | Canonical URI of the underlying asset (console URL, API, etc.). |
  | `tags` | `[String.t()]` | Cross-cutting labels. Example: `["sales", "orders"]`. |
  | `timestamp` | `String.t() \\| nil` | ISO 8601 last-modified time. Example: `"2026-05-28T14:30:00Z"`. |
  | `meta` | `map()` | Producer extension keys (string keys). Example: `%{"owner" => "data-eng"}`. |
  | `body` | `String.t()` | Markdown body after the frontmatter fence. |
  | `links` | `[ExOKF.Link.t()]` | Links extracted from `body`. |
  | `raw_frontmatter` | `String.t() \\| nil` | Original YAML text between fences when available (for lossless tooling). |

  ## Example

      %ExOKF.Concept{
        id: "tables/orders",
        path: "tables/orders.md",
        type: "BigQuery Table",
        title: "Orders",
        description: "One row per completed customer order.",
        resource: "https://console.cloud.google.com/bigquery?p=acme&d=sales&t=orders",
        tags: ["sales", "orders"],
        timestamp: "2026-05-28T00:00:00Z",
        meta: %{"sla_minutes" => 30},
        body: "# Schema\\n\\n| Column | Type |\\n",
        links: [
          %ExOKF.Link{
            text: "customers",
            target: "/tables/customers.md",
            kind: :internal,
            concept_id: "tables/customers",
            source_path: "tables/orders.md"
          }
        ],
        raw_frontmatter: "type: BigQuery Table\\ntitle: Orders\\n"
      }
  """

  alias ExOKF.Link

  @known_fields ~w(type title description resource tags timestamp)a

  @typedoc """
  An OKF concept.

  See the module documentation for field meanings and a full structural example.
  """
  @type t :: %__MODULE__{
          id: String.t(),
          path: String.t(),
          type: String.t() | nil,
          title: String.t() | nil,
          description: String.t() | nil,
          resource: String.t() | nil,
          tags: [String.t()],
          timestamp: String.t() | nil,
          meta: map(),
          body: String.t(),
          links: [Link.t()],
          raw_frontmatter: String.t() | nil
        }

  @enforce_keys [:id, :path]
  defstruct id: nil,
            path: nil,
            type: nil,
            title: nil,
            description: nil,
            resource: nil,
            tags: [],
            timestamp: nil,
            meta: %{},
            body: "",
            links: [],
            raw_frontmatter: nil

  @doc """
  Returns the known OKF frontmatter field names as atoms.

  These are the fields defined by the OKF v0.1 spec (`type` required;
  the rest recommended). Any other frontmatter key is treated as an extension
  and stored in `meta`.

  ## Examples

      iex> ExOKF.Concept.known_fields()
      [:type, :title, :description, :resource, :tags, :timestamp]
  """
  @spec known_fields() :: [atom()]
  def known_fields, do: @known_fields

  @doc """
  Returns a display title for the concept.

  Uses `title` when present and non-empty; otherwise derives a humanized name
  from the basename of `id` (e.g. `"tables/customer_orders"` → `"Customer Orders"`).

  ## Parameters

    * `concept` (`t:t/0`) — concept to title

  ## Examples

      iex> ExOKF.Concept.display_title(%ExOKF.Concept{id: "tables/orders", path: "tables/orders.md", title: "Orders"})
      "Orders"

      iex> ExOKF.Concept.display_title(%ExOKF.Concept{id: "foo/bar_baz", path: "foo/bar_baz.md"})
      "Bar Baz"
  """
  @spec display_title(t()) :: String.t()
  def display_title(%__MODULE__{title: title}) when is_binary(title) and title != "" do
    title
  end

  def display_title(%__MODULE__{id: id}) do
    id |> Path.basename() |> humanize()
  end

  @doc """
  Builds a concept from a relative path and parsed frontmatter/body.

  Used by `ExOKF.Parser`. Known OKF keys are lifted onto struct fields;
  everything else lands in `meta`.

  ## Parameters

    * `rel_path` (`String.t()`) — bundle-relative path, e.g. `"tables/orders.md"`
    * `frontmatter` (`map() \\| nil`) — parsed YAML map (string or atom keys)
    * `body` (`String.t()`) — markdown body after the closing `---`
    * `links` (`[ExOKF.Link.t()]`) — optional pre-extracted links (default `[]`)
    * `raw_frontmatter` (`String.t() \\| nil`) — optional original YAML text

  ## Examples

      iex> c = ExOKF.Concept.from_parsed(
      ...>   "tables/orders.md",
      ...>   %{"type" => "BigQuery Table", "title" => "Orders", "owner" => "sales"},
      ...>   "# Schema\\n"
      ...> )
      iex> {c.id, c.type, c.meta["owner"]}
      {"tables/orders", "BigQuery Table", "sales"}
  """
  @spec from_parsed(String.t(), map() | nil, String.t(), [Link.t()], String.t() | nil) :: t()
  def from_parsed(rel_path, frontmatter, body, links \\ [], raw_frontmatter \\ nil) do
    id = ExOKF.Path.concept_id(rel_path)
    fm = frontmatter || %{}

    {known, meta} = split_frontmatter(fm)

    %__MODULE__{
      id: id,
      path: rel_path,
      type: string_or_nil(known["type"]),
      title: string_or_nil(known["title"]),
      description: string_or_nil(known["description"]),
      resource: string_or_nil(known["resource"]),
      tags: normalize_tags(known["tags"]),
      timestamp: string_or_nil(known["timestamp"]),
      meta: meta,
      body: body || "",
      links: links,
      raw_frontmatter: raw_frontmatter
    }
  end

  @doc """
  Returns a frontmatter map suitable for serialization.

  Includes known OKF fields (when present) and all extension keys from `meta`.
  Used by `ExOKF.Writer` for lossless round-trips.

  ## Parameters

    * `concept` (`t:t/0`) — concept to serialize

  ## Examples

      iex> c = %ExOKF.Concept{
      ...>   id: "x",
      ...>   path: "x.md",
      ...>   type: "Metric",
      ...>   title: "Revenue",
      ...>   meta: %{"unit" => "USD"}
      ...> }
      iex> ExOKF.Concept.frontmatter_map(c)
      %{"type" => "Metric", "title" => "Revenue", "unit" => "USD"}
  """
  @spec frontmatter_map(t()) :: map()
  def frontmatter_map(%__MODULE__{} = c) do
    base =
      %{}
      |> put_if("type", c.type)
      |> put_if("title", c.title)
      |> put_if("description", c.description)
      |> put_if("resource", c.resource)
      |> put_if("tags", if(c.tags == [], do: nil, else: c.tags))
      |> put_if("timestamp", c.timestamp)

    Map.merge(stringify_keys(c.meta), base)
  end

  defp split_frontmatter(fm) when is_map(fm) do
    string_fm = stringify_keys(fm)

    known =
      Map.take(string_fm, Enum.map(@known_fields, &Atom.to_string/1))

    meta =
      Map.drop(string_fm, Enum.map(@known_fields, &Atom.to_string/1))

    {known, atomize_meta(meta)}
  end

  defp atomize_meta(map) do
    Map.new(map, fn {k, v} -> {to_string(k), v} end)
  end

  defp stringify_keys(map) do
    Map.new(map, fn
      {k, v} when is_atom(k) -> {Atom.to_string(k), v}
      {k, v} -> {to_string(k), v}
    end)
  end

  defp normalize_tags(nil), do: []
  defp normalize_tags(tags) when is_list(tags), do: Enum.map(tags, &to_string/1)
  defp normalize_tags(tag) when is_binary(tag), do: [tag]
  defp normalize_tags(_), do: []

  defp string_or_nil(nil), do: nil
  defp string_or_nil(v) when is_binary(v), do: v
  defp string_or_nil(v), do: to_string(v)

  defp put_if(map, _key, nil), do: map
  defp put_if(map, key, value), do: Map.put(map, key, value)

  defp humanize(name) do
    name
    |> String.replace(~r/[-_]/, " ")
    |> String.split()
    |> Enum.map_join(" ", &String.capitalize/1)
  end
end
