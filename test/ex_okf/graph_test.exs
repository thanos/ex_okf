defmodule ExOKF.GraphTest do
  use ExUnit.Case, async: true

  alias ExOKF.Graph.Adjacency

  test "reachable respects max_depth" do
    bundle = ExOKF.TestSupport.sample_bundle()
    # orders -> customers (depth 1); orders -> sales (depth 1); sales -> orders/customers
    depth1 = ExOKF.Graph.reachable(bundle, "tables/orders", max_depth: 1)
    assert "tables/customers" in depth1
    assert "datasets/sales" in depth1
  end

  test "stats and edges" do
    bundle = ExOKF.TestSupport.sample_bundle()
    stats = ExOKF.Graph.stats(bundle)
    assert stats.nodes == 3
    assert stats.edges >= 3
    assert is_list(ExOKF.Graph.edges(bundle))
  end

  test "ensure_indexed paths for neighbors and edges" do
    {:ok, bundle} = ExOKF.load(ExOKF.TestSupport.sample_fixture_path(), build_graph: false)
    assert bundle.graph == nil
    assert is_list(ExOKF.Graph.neighbors(bundle, "tables/orders"))
    assert is_list(ExOKF.Graph.reverse_neighbors(bundle, "tables/customers"))
    assert is_list(ExOKF.Graph.reachable(bundle, "tables/orders", max_depth: 1))
    assert is_list(ExOKF.Graph.edges(bundle))
    assert ExOKF.Graph.stats(bundle).backend == ExOKF.Graph.Adjacency
  end

  test "graphblas backend API" do
    bundle = ExOKF.TestSupport.sample_bundle()
    indexed = ExOKF.Graph.index(bundle, ExOKF.Graph.GraphBLAS)
    %{data: data} = indexed.graph

    assert ExOKF.Graph.GraphBLAS.neighbors(data, "tables/orders") ==
             ExOKF.Graph.neighbors(bundle, "tables/orders")

    assert ExOKF.Graph.GraphBLAS.reverse_neighbors(data, "tables/customers") != []
    assert ExOKF.Graph.GraphBLAS.reachable(data, "tables/orders", max_depth: 1) != []
    assert ExOKF.Graph.GraphBLAS.has_edge?(data, "tables/orders", "tables/customers")
    assert ExOKF.Graph.GraphBLAS.edge_count(data) == length(ExOKF.Graph.GraphBLAS.edges(data))
    assert ExOKF.Graph.GraphBLAS.node_count(data) == 3
    assert is_integer(ExOKF.Graph.GraphBLAS.index_of(data, "tables/orders"))
    assert ExOKF.Graph.GraphBLAS.id_of(data, 0) != nil
  end

  test "backends/0 lists both" do
    assert ExOKF.Graph.Adjacency in ExOKF.Graph.backends()
    assert ExOKF.Graph.GraphBLAS in ExOKF.Graph.backends()
  end

  test "cycle detection" do
    dir =
      ExOKF.TestSupport.write_temp_bundle(%{
        "a.md" => """
        ---
        type: Reference
        title: A
        ---

        to [b](./b.md)
        """,
        "b.md" => """
        ---
        type: Reference
        title: B
        ---

        to [a](./a.md)
        """
      })

    {:ok, bundle} = ExOKF.load(dir)
    assert Adjacency.cyclic?(bundle.graph.data)
  end
end
