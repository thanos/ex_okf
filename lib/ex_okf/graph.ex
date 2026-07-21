defmodule ExOKF.Graph do
  @moduledoc """
  Graph indexing and traversal over OKF concept links.

  Dispatches to an `ExOKF.Graph.Backend` implementation. The default is the
  native adjacency backend (`ExOKF.Graph.Adjacency`).

  After indexing, `bundle.graph` is `%{backend: module(), data: term()}`.

  ## Example

      {:ok, bundle} = ExOKF.load("path/to/bundle")
      bundle = ExOKF.Graph.index(bundle)
      ExOKF.Graph.neighbors(bundle, "tables/orders")
      #=> ["datasets/sales", "tables/customers"]

      ExOKF.Graph.stats(bundle)
      #=> %{nodes: 3, edges: 6, backend: ExOKF.Graph.Adjacency}
  """

  alias ExOKF.Bundle
  alias ExOKF.Graph.{Adjacency, GraphBLAS}

  @typedoc """
  A module implementing `ExOKF.Graph.Backend`.

  ## Examples

      ExOKF.Graph.Adjacency
      ExOKF.Graph.GraphBLAS
  """
  @type backend :: module()

  @doc """
  Indexes the bundle's internal links using the given backend.

  ## Parameters

    * `bundle` (`ExOKF.Bundle.t()`) — loaded OKF bundle
    * `backend` (`t:backend/0`) — backend module (default `ExOKF.Graph.Adjacency`)

  ## Returns

  The same bundle with `graph` set to `%{backend: module(), data: term()}`.

  ## Examples

      iex> bundle = ExOKF.TestSupport.sample_bundle()
      iex> indexed = ExOKF.Graph.index(bundle, ExOKF.Graph.Adjacency)
      iex> indexed.graph.backend
      ExOKF.Graph.Adjacency
  """
  @spec index(Bundle.t(), backend()) :: Bundle.t()
  def index(%Bundle{} = bundle, backend \\ Adjacency) do
    graph = backend.build(bundle)
    Bundle.put_graph(bundle, %{backend: backend, data: graph})
  end

  @doc """
  Returns outbound neighbors of a concept.

  Lazily indexes the bundle with the default backend when `graph` is `nil`.

  ## Parameters

    * `bundle` (`ExOKF.Bundle.t()`) — loaded OKF bundle
    * `id` (`String.t()`) — concept id

  ## Examples

      iex> bundle = ExOKF.TestSupport.sample_bundle()
      iex> "tables/customers" in ExOKF.Graph.neighbors(bundle, "tables/orders")
      true
  """
  @spec neighbors(Bundle.t(), String.t()) :: [String.t()]
  def neighbors(%Bundle{graph: %{backend: backend, data: data}}, id) do
    backend.neighbors(data, id)
  end

  def neighbors(%Bundle{} = bundle, id) do
    bundle |> ensure_indexed() |> neighbors(id)
  end

  @doc """
  Returns inbound neighbors (backlinks) of a concept.

  ## Parameters

    * `bundle` (`ExOKF.Bundle.t()`) — loaded OKF bundle
    * `id` (`String.t()`) — concept id

  ## Examples

      iex> bundle = ExOKF.TestSupport.sample_bundle()
      iex> "tables/orders" in ExOKF.Graph.reverse_neighbors(bundle, "tables/customers")
      true
  """
  @spec reverse_neighbors(Bundle.t(), String.t()) :: [String.t()]
  def reverse_neighbors(%Bundle{graph: %{backend: backend, data: data}}, id) do
    backend.reverse_neighbors(data, id)
  end

  def reverse_neighbors(%Bundle{} = bundle, id) do
    bundle |> ensure_indexed() |> reverse_neighbors(id)
  end

  @doc """
  Returns concept ids reachable from `id`.

  ## Parameters

    * `bundle` (`ExOKF.Bundle.t()`) — loaded OKF bundle
    * `id` (`String.t()`) — start concept id
    * `opts` (`keyword()`) — passed to the backend:
      * `:max_depth` (`pos_integer() \\| :infinity`) — hop limit (default `:infinity`)
      * `:include_self` (`boolean()`) — include `id` (default `false`)

  ## Examples

      iex> bundle = ExOKF.TestSupport.sample_bundle()
      iex> ExOKF.Graph.reachable(bundle, "tables/orders", max_depth: 1) |> Enum.sort()
      ["datasets/sales", "tables/customers"]
  """
  @spec reachable(Bundle.t(), String.t(), keyword()) :: [String.t()]
  def reachable(bundle, id, opts \\ [])

  def reachable(%Bundle{graph: %{backend: backend, data: data}}, id, opts) do
    backend.reachable(data, id, opts)
  end

  def reachable(%Bundle{} = bundle, id, opts) do
    bundle |> ensure_indexed() |> reachable(id, opts)
  end

  @doc """
  Returns all directed edges `{from, to}`.

  ## Parameters

    * `bundle` (`ExOKF.Bundle.t()`) — loaded OKF bundle

  ## Examples

      iex> bundle = ExOKF.TestSupport.sample_bundle()
      iex> {"tables/orders", "tables/customers"} in ExOKF.Graph.edges(bundle)
      true
  """
  @spec edges(Bundle.t()) :: [{String.t(), String.t()}]
  def edges(%Bundle{graph: %{backend: backend, data: data}}) do
    backend.edges(data)
  end

  def edges(%Bundle{} = bundle), do: bundle |> ensure_indexed() |> edges()

  @doc """
  Returns graph summary statistics.

  ## Parameters

    * `bundle` (`ExOKF.Bundle.t()`) — loaded OKF bundle

  ## Returns

  `%{nodes: non_neg_integer(), edges: non_neg_integer(), backend: module()}`

  ## Examples

      iex> bundle = ExOKF.TestSupport.sample_bundle()
      iex> stats = ExOKF.Graph.stats(bundle)
      iex> {stats.nodes, stats.backend}
      {3, ExOKF.Graph.Adjacency}
  """
  @spec stats(Bundle.t()) :: %{
          nodes: non_neg_integer(),
          edges: non_neg_integer(),
          backend: module()
        }
  def stats(%Bundle{graph: %{backend: backend, data: data}}) do
    %{
      nodes: backend.node_count(data),
      edges: backend.edge_count(data),
      backend: backend
    }
  end

  def stats(%Bundle{} = bundle), do: bundle |> ensure_indexed() |> stats()

  @doc """
  Lists available graph backend modules.

  ## Examples

      iex> ExOKF.Graph.backends()
      [ExOKF.Graph.Adjacency, ExOKF.Graph.GraphBLAS]
  """
  @spec backends() :: [module()]
  def backends, do: [Adjacency, GraphBLAS]

  defp ensure_indexed(%Bundle{graph: nil} = bundle), do: index(bundle)
  defp ensure_indexed(%Bundle{} = bundle), do: bundle
end
