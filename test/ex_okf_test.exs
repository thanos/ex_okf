defmodule ExOKFTest do
  use ExUnit.Case, async: true
  doctest ExOKF
  doctest ExOKF.Query

  alias ExOKF.{Bundle, Concept, Diagnostics}

  setup do
    {:ok, sample: ExOKF.TestSupport.sample_bundle(), minimal: ExOKF.TestSupport.minimal_bundle()}
  end

  test "loads sample bundle", %{sample: bundle} do
    assert Bundle.size(bundle) == 3
    assert bundle.okf_version == "0.1"
    assert Bundle.has_concept?(bundle, "tables/orders")
    assert map_size(bundle.indexes) == 3
    assert map_size(bundle.logs) == 1
  end

  test "preserves unknown frontmatter", %{minimal: bundle} do
    hello = Bundle.get_concept(bundle, "hello")
    assert hello.meta["custom_field"] == "preserved"
  end

  test "validate accepts warnings without failing", %{sample: bundle} do
    assert {:ok, diags} = ExOKF.validate(bundle)
    warnings = Diagnostics.by_severity(diags, :warning)
    assert Enum.any?(warnings, &(&1.code == :broken_internal_link))
  end

  test "validate rejects missing type" do
    dir =
      ExOKF.TestSupport.write_temp_bundle(%{
        "bad.md" => """
        ---
        title: No Type
        ---

        Body.
        """
      })

    {:ok, bundle} = ExOKF.load(dir)
    assert {:error, diags} = ExOKF.validate(bundle)
    assert Enum.any?(diags.entries, &(&1.code == :missing_type))
  after
    # cleaned by OS tmp
    :ok
  end

  test "round-trip write preserves concepts", %{sample: bundle} do
    dest = Path.join(System.tmp_dir!(), "ex_okf_roundtrip_#{System.unique_integer([:positive])}")
    assert :ok = ExOKF.write(bundle, dest)
    {:ok, reloaded} = ExOKF.load(dest)

    assert Bundle.concept_ids(bundle) == Bundle.concept_ids(reloaded)

    for id <- Bundle.concept_ids(bundle) do
      a = Bundle.get_concept(bundle, id)
      b = Bundle.get_concept(reloaded, id)
      assert a.type == b.type
      assert a.title == b.title
      assert a.tags == b.tags
      assert String.trim(a.body) == String.trim(b.body)
    end
  end

  test "query by type and tag", %{sample: bundle} do
    tables = ExOKF.query(bundle, type: "BigQuery Table")
    assert length(tables) == 2

    sales = ExOKF.query(bundle, tag: "orders")
    assert Enum.map(sales, & &1.id) == ["tables/orders"]
  end

  test "context assembly", %{sample: bundle} do
    assert {:ok, ctx} = ExOKF.context(bundle, "tables/orders", depth: 2, token_budget: 5000)
    assert ctx.seed == "tables/orders"
    assert hd(ctx.chunks).concept_id == "tables/orders"
    prompt = ExOKF.Context.to_prompt(ctx)
    assert prompt =~ "tables/orders"
  end

  test "graph neighbors", %{sample: bundle} do
    assert "tables/customers" in ExOKF.Graph.neighbors(bundle, "tables/orders")
    assert "datasets/sales" in ExOKF.Graph.neighbors(bundle, "tables/orders")
    assert "tables/orders" in ExOKF.Graph.reverse_neighbors(bundle, "tables/customers")
  end

  test "graphblas backend builds index maps", %{sample: bundle} do
    indexed = ExOKF.Graph.index(bundle, ExOKF.Graph.GraphBLAS)
    %{data: data} = indexed.graph
    assert ExOKF.Graph.GraphBLAS.index_of(data, "tables/orders") != nil
    assert ExOKF.Graph.edges(indexed) == ExOKF.Graph.edges(bundle)
  end

  test "display title falls back to filename" do
    c = %Concept{id: "foo/bar_baz", path: "foo/bar_baz.md"}
    assert Concept.display_title(c) == "Bar Baz"
  end
end
