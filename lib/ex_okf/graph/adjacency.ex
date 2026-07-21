defmodule ExOKF.Graph.Adjacency do
  @moduledoc """
  Native adjacency-list graph backend implementing `ExOKF.Graph.Backend`.

  Builds directed edges from internal markdown links between concepts.
  Suitable for typical knowledge bundles; swap in `ExOKF.Graph.GraphBLAS`
  for large-scale sparse algebra in v0.2+.

  ## Fields

  | Field | Type | Description |
  |-------|------|-------------|
  | `outbound` | `%{optional(String.t()) => MapSet.t(String.t())}` | Concept id → set of linked targets. |
  | `inbound` | `%{optional(String.t()) => MapSet.t(String.t())}` | Concept id → set of backlink sources. |
  | `nodes` | `MapSet.t(String.t())` | All concept ids present when the graph was built. |

  ## Example

      %ExOKF.Graph.Adjacency{
        outbound: %{"tables/orders" => MapSet.new(["tables/customers", "datasets/sales"])},
        inbound: %{"tables/customers" => MapSet.new(["tables/orders", "datasets/sales"])},
        nodes: MapSet.new(["tables/orders", "tables/customers", "datasets/sales"])
      }
  """

  @behaviour ExOKF.Graph.Backend

  alias ExOKF.{Bundle, Link}

  @typedoc """
  Native adjacency graph.

  See the module documentation for field meanings.
  """
  @type t :: %__MODULE__{
          outbound: %{optional(String.t()) => MapSet.t(String.t())},
          inbound: %{optional(String.t()) => MapSet.t(String.t())},
          nodes: MapSet.t(String.t())
        }

  defstruct outbound: %{}, inbound: %{}, nodes: MapSet.new()

  @doc """
  Builds an adjacency graph from the bundle's internal links.

  ## Parameters

    * `bundle` (`ExOKF.Bundle.t()`) — loaded OKF bundle

  ## Examples

      iex> bundle = ExOKF.TestSupport.sample_bundle()
      iex> graph = ExOKF.Graph.Adjacency.build(bundle)
      iex> "tables/customers" in ExOKF.Graph.Adjacency.neighbors(graph, "tables/orders")
      true
  """
  @impl true
  @spec build(Bundle.t()) :: t()
  def build(%Bundle{} = bundle) do
    nodes = MapSet.new(Map.keys(bundle.concepts))

    edges =
      bundle
      |> Bundle.concepts()
      |> Enum.flat_map(fn concept ->
        concept.links
        |> Enum.filter(&Link.internal?/1)
        |> Enum.map(&{concept.id, &1.concept_id})
      end)
      |> Enum.uniq()

    {outbound, inbound} =
      Enum.reduce(edges, {%{}, %{}}, fn {from, to}, {out, inn} ->
        out = Map.update(out, from, MapSet.new([to]), &MapSet.put(&1, to))
        inn = Map.update(inn, to, MapSet.new([from]), &MapSet.put(&1, from))
        {out, inn}
      end)

    %__MODULE__{outbound: outbound, inbound: inbound, nodes: nodes}
  end

  @doc """
  Returns sorted outbound neighbors of `id`.

  ## Parameters

    * `graph` (`t:t/0`) — adjacency graph
    * `id` (`String.t()`) — concept id
  """
  @impl true
  @spec neighbors(t(), String.t()) :: [String.t()]
  def neighbors(%__MODULE__{outbound: out}, id) do
    out |> Map.get(id, MapSet.new()) |> MapSet.to_list() |> Enum.sort()
  end

  @doc """
  Returns sorted inbound neighbors (backlinks) of `id`.

  ## Parameters

    * `graph` (`t:t/0`) — adjacency graph
    * `id` (`String.t()`) — concept id
  """
  @impl true
  @spec reverse_neighbors(t(), String.t()) :: [String.t()]
  def reverse_neighbors(%__MODULE__{inbound: inn}, id) do
    inn |> Map.get(id, MapSet.new()) |> MapSet.to_list() |> Enum.sort()
  end

  @doc """
  Returns concept ids reachable from `id`.

  ## Parameters

    * `graph` (`t:t/0`) — adjacency graph
    * `id` (`String.t()`) — start concept id
    * `opts` (`keyword()`) — `:max_depth` (`pos_integer() \\| :infinity`) and
      `:include_self` (`boolean()`)

  ## Examples

      iex> bundle = ExOKF.TestSupport.sample_bundle()
      iex> g = bundle.graph.data
      iex> "tables/customers" in ExOKF.Graph.Adjacency.reachable(g, "tables/orders", max_depth: 1)
      true
  """
  @impl true
  @spec reachable(t(), String.t(), keyword()) :: [String.t()]
  def reachable(%__MODULE__{} = graph, id, opts \\ []) do
    max_depth = Keyword.get(opts, :max_depth, :infinity)
    include_self = Keyword.get(opts, :include_self, false)

    visited = bfs(graph, id, max_depth)

    visited =
      if include_self do
        MapSet.put(visited, id)
      else
        MapSet.delete(visited, id)
      end

    visited |> MapSet.to_list() |> Enum.sort()
  end

  @doc """
  Returns `true` when a directed edge `from → to` exists.

  ## Parameters

    * `graph` (`t:t/0`) — adjacency graph
    * `from` (`String.t()`) — source concept id
    * `to` (`String.t()`) — target concept id
  """
  @impl true
  @spec has_edge?(t(), String.t(), String.t()) :: boolean()
  def has_edge?(%__MODULE__{outbound: out}, from, to) do
    case Map.fetch(out, from) do
      {:ok, set} -> MapSet.member?(set, to)
      :error -> false
    end
  end

  @doc """
  Returns all directed edges as `{from, to}` tuples, sorted.

  ## Parameters

    * `graph` (`t:t/0`) — adjacency graph
  """
  @impl true
  @spec edges(t()) :: [{String.t(), String.t()}]
  def edges(%__MODULE__{outbound: out}) do
    out
    |> Enum.flat_map(fn {from, set} -> Enum.map(set, &{from, &1}) end)
    |> Enum.sort()
  end

  @doc """
  Returns the number of concept nodes.

  ## Parameters

    * `graph` (`t:t/0`) — adjacency graph
  """
  @impl true
  @spec node_count(t()) :: non_neg_integer()
  def node_count(%__MODULE__{nodes: nodes}), do: MapSet.size(nodes)

  @doc """
  Returns the number of directed edges.

  ## Parameters

    * `graph` (`t:t/0`) — adjacency graph
  """
  @impl true
  @spec edge_count(t()) :: non_neg_integer()
  def edge_count(%__MODULE__{} = graph), do: length(edges(graph))

  @doc """
  Returns `true` when the directed graph contains a cycle.

  Uses DFS with a recursion stack (not plain BFS reachability).

  ## Parameters

    * `graph` (`t:t/0`) — adjacency graph

  ## Examples

      iex> bundle = ExOKF.TestSupport.sample_bundle()
      iex> is_boolean(ExOKF.Graph.Adjacency.cyclic?(bundle.graph.data))
      true
  """
  @spec cyclic?(t()) :: boolean()
  def cyclic?(%__MODULE__{} = graph) do
    graph.nodes
    |> MapSet.to_list()
    |> Enum.reduce_while({MapSet.new(), MapSet.new()}, fn node, {visited, stack} ->
      case dfs_cycle?(graph, node, visited, stack) do
        {:cycle, _} -> {:halt, :cycle}
        {:ok, visited} -> {:cont, {visited, MapSet.new()}}
      end
    end)
    |> Kernel.==(:cycle)
  end

  defp dfs_cycle?(graph, node, visited, stack) do
    cond do
      MapSet.member?(stack, node) ->
        {:cycle, visited}

      MapSet.member?(visited, node) ->
        {:ok, visited}

      true ->
        visited = MapSet.put(visited, node)
        stack = MapSet.put(stack, node)

        Enum.reduce_while(neighbors(graph, node), {:ok, visited}, fn n, {:ok, vis} ->
          case dfs_cycle?(graph, n, vis, stack) do
            {:cycle, _} = cycle -> {:halt, cycle}
            {:ok, vis} -> {:cont, {:ok, vis}}
          end
        end)
    end
  end

  defp bfs(graph, start, max_depth) do
    queue = :queue.in({start, 0}, :queue.new())
    do_bfs(graph, queue, MapSet.new(), max_depth)
  end

  defp do_bfs(graph, queue, visited, max_depth) do
    case :queue.out(queue) do
      {:empty, _} ->
        visited

      {{:value, {id, depth}}, queue} ->
        visit_bfs_node(graph, id, depth, queue, visited, max_depth)
    end
  end

  defp visit_bfs_node(graph, id, depth, queue, visited, max_depth) do
    if MapSet.member?(visited, id) do
      do_bfs(graph, queue, visited, max_depth)
    else
      visited = MapSet.put(visited, id)
      queue = enqueue_neighbors(graph, id, depth, queue, visited, max_depth)
      do_bfs(graph, queue, visited, max_depth)
    end
  end

  defp enqueue_neighbors(graph, id, depth, queue, visited, max_depth) do
    if continue_expand?(depth, max_depth) do
      Enum.reduce(neighbors(graph, id), queue, fn neighbor, q ->
        enqueue_if_new(q, neighbor, depth + 1, visited)
      end)
    else
      queue
    end
  end

  defp enqueue_if_new(queue, neighbor, depth, visited) do
    if MapSet.member?(visited, neighbor) do
      queue
    else
      :queue.in({neighbor, depth}, queue)
    end
  end

  defp continue_expand?(_depth, :infinity), do: true
  defp continue_expand?(depth, max_depth) when is_integer(max_depth), do: depth < max_depth
end
