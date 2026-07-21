defmodule ExOKF.Graph.GraphBLAS do
  @moduledoc """
  GraphBLAS-backed sparse graph (ExOKF extension).

  Maps concept identifiers onto dense integer indices and will use
  `ex_graphblas` sparse relations for reachability, transitive closure,
  dependency analysis, and cycle detection.

  Full acceleration lands in **v0.2**. In v0.1 this module implements the
  `ExOKF.Graph.Backend` behaviour by delegating to `ExOKF.Graph.Adjacency`
  so callers can select the backend without changing code paths.

  ## Fields

  | Field | Type | Description |
  |-------|------|-------------|
  | `adjacency` | `ExOKF.Graph.Adjacency.t()` | Underlying adjacency graph used for v0.1 queries. |
  | `id_to_index` | `%{optional(String.t()) => non_neg_integer()}` | Concept id → dense index. |
  | `index_to_id` | `%{optional(non_neg_integer()) => String.t()}` | Dense index → concept id. |

  ## Example

      %ExOKF.Graph.GraphBLAS{
        adjacency: %ExOKF.Graph.Adjacency{},
        id_to_index: %{"datasets/sales" => 0, "tables/customers" => 1, "tables/orders" => 2},
        index_to_id: %{0 => "datasets/sales", 1 => "tables/customers", 2 => "tables/orders"}
      }
  """

  @behaviour ExOKF.Graph.Backend

  alias ExOKF.Bundle
  alias ExOKF.Graph.Adjacency

  @typedoc """
  GraphBLAS-oriented graph handle (v0.1 delegates compute to adjacency).

  See the module documentation for field meanings.
  """
  @type t :: %__MODULE__{
          adjacency: Adjacency.t(),
          id_to_index: %{optional(String.t()) => non_neg_integer()},
          index_to_id: %{optional(non_neg_integer()) => String.t()}
        }

  defstruct adjacency: nil, id_to_index: %{}, index_to_id: %{}

  @doc """
  Builds a GraphBLAS handle with dense id↔index maps.

  ## Parameters

    * `bundle` (`ExOKF.Bundle.t()`) — loaded OKF bundle

  ## Examples

      iex> bundle = ExOKF.TestSupport.sample_bundle()
      iex> g = ExOKF.Graph.GraphBLAS.build(bundle)
      iex> is_integer(ExOKF.Graph.GraphBLAS.index_of(g, "tables/orders"))
      true
  """
  @impl true
  @spec build(Bundle.t()) :: t()
  def build(%Bundle{} = bundle) do
    adjacency = Adjacency.build(bundle)
    ids = bundle |> Bundle.concept_ids() |> Enum.sort()

    {id_to_index, index_to_id} =
      ids
      |> Enum.with_index()
      |> Enum.reduce({%{}, %{}}, fn {id, idx}, {i2x, x2i} ->
        {Map.put(i2x, id, idx), Map.put(x2i, idx, id)}
      end)

    %__MODULE__{
      adjacency: adjacency,
      id_to_index: id_to_index,
      index_to_id: index_to_id
    }
  end

  @doc """
  Returns sorted outbound neighbors of `id` (delegates to adjacency).

  ## Parameters

    * `graph` (`t:t/0`) — GraphBLAS handle
    * `id` (`String.t()`) — concept id
  """
  @impl true
  @spec neighbors(t(), String.t()) :: [String.t()]
  def neighbors(%__MODULE__{adjacency: adj}, id), do: Adjacency.neighbors(adj, id)

  @doc """
  Returns sorted inbound neighbors of `id` (delegates to adjacency).

  ## Parameters

    * `graph` (`t:t/0`) — GraphBLAS handle
    * `id` (`String.t()`) — concept id
  """
  @impl true
  @spec reverse_neighbors(t(), String.t()) :: [String.t()]
  def reverse_neighbors(%__MODULE__{adjacency: adj}, id), do: Adjacency.reverse_neighbors(adj, id)

  @doc """
  Returns concept ids reachable from `id` (delegates to adjacency).

  ## Parameters

    * `graph` (`t:t/0`) — GraphBLAS handle
    * `id` (`String.t()`) — start concept id
    * `opts` (`keyword()`) — see `ExOKF.Graph.Adjacency.reachable/3`
  """
  @impl true
  @spec reachable(t(), String.t(), keyword()) :: [String.t()]
  def reachable(%__MODULE__{adjacency: adj}, id, opts \\ []),
    do: Adjacency.reachable(adj, id, opts)

  @doc """
  Returns `true` when edge `from → to` exists (delegates to adjacency).

  ## Parameters

    * `graph` (`t:t/0`) — GraphBLAS handle
    * `from` (`String.t()`) — source concept id
    * `to` (`String.t()`) — target concept id
  """
  @impl true
  @spec has_edge?(t(), String.t(), String.t()) :: boolean()
  def has_edge?(%__MODULE__{adjacency: adj}, from, to), do: Adjacency.has_edge?(adj, from, to)

  @doc """
  Returns all directed edges (delegates to adjacency).

  ## Parameters

    * `graph` (`t:t/0`) — GraphBLAS handle
  """
  @impl true
  @spec edges(t()) :: [{String.t(), String.t()}]
  def edges(%__MODULE__{adjacency: adj}), do: Adjacency.edges(adj)

  @doc """
  Returns the number of concept nodes (delegates to adjacency).

  ## Parameters

    * `graph` (`t:t/0`) — GraphBLAS handle
  """
  @impl true
  @spec node_count(t()) :: non_neg_integer()
  def node_count(%__MODULE__{adjacency: adj}), do: Adjacency.node_count(adj)

  @doc """
  Returns the number of directed edges (delegates to adjacency).

  ## Parameters

    * `graph` (`t:t/0`) — GraphBLAS handle
  """
  @impl true
  @spec edge_count(t()) :: non_neg_integer()
  def edge_count(%__MODULE__{adjacency: adj}), do: Adjacency.edge_count(adj)

  @doc """
  Returns the dense integer index for a concept id, or `nil` if unmapped.

  ## Parameters

    * `graph` (`t:t/0`) — GraphBLAS handle
    * `id` (`String.t()`) — concept id

  ## Examples

      iex> g = ExOKF.Graph.GraphBLAS.build(ExOKF.TestSupport.sample_bundle())
      iex> ExOKF.Graph.GraphBLAS.index_of(g, "missing")
      nil
  """
  @spec index_of(t(), String.t()) :: non_neg_integer() | nil
  def index_of(%__MODULE__{id_to_index: map}, id), do: Map.get(map, id)

  @doc """
  Returns the concept id for a dense integer index, or `nil` if unmapped.

  ## Parameters

    * `graph` (`t:t/0`) — GraphBLAS handle
    * `index` (`non_neg_integer()`) — dense index

  ## Examples

      iex> g = ExOKF.Graph.GraphBLAS.build(ExOKF.TestSupport.sample_bundle())
      iex> id = ExOKF.Graph.GraphBLAS.id_of(g, 0)
      iex> is_binary(id)
      true
  """
  @spec id_of(t(), non_neg_integer()) :: String.t() | nil
  def id_of(%__MODULE__{index_to_id: map}, index), do: Map.get(map, index)
end
