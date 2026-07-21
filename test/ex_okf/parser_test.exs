defmodule ExOKF.ParserTest do
  use ExUnit.Case, async: true

  alias ExOKF.{Bundle, Markdown, Path}

  test "resolves absolute and relative internal targets" do
    assert Path.resolve_internal_target("tables/orders.md", "/tables/customers.md") ==
             "tables/customers"

    assert Path.resolve_internal_target("tables/orders.md", "./customers.md") ==
             "tables/customers"

    assert Path.resolve_internal_target("tables/orders.md", "../datasets/sales.md") ==
             "datasets/sales"

    assert Path.resolve_internal_target("a.md", "https://example.com") == nil
    assert Path.resolve_internal_target("a.md", "#anchor") == nil
  end

  test "extracts links from markdown" do
    body = "See [customers](/tables/customers.md) and [docs](https://example.com)."
    links = Markdown.extract_links(body, "tables/orders.md")

    assert Enum.any?(links, &(&1.kind == :internal and &1.concept_id == "tables/customers"))
    assert Enum.any?(links, &(&1.kind == :external))
  end

  test "skips image links" do
    body = "![chart](./chart.png) and [real](./other.md)"
    links = Markdown.extract_links(body, "x.md")
    assert length(links) == 1
    assert hd(links).concept_id == "other"
  end

  test "parse errors become diagnostics" do
    dir =
      ExOKF.TestSupport.write_temp_bundle(%{
        "ok.md" => """
        ---
        type: Reference
        title: OK
        ---

        fine
        """,
        "broken.md" => """
        ---
        type: [unclosed
        ---

        body
        """
      })

    {:ok, bundle} = ExOKF.load(dir)
    assert Bundle.has_concept?(bundle, "ok")
    assert ExOKF.Diagnostics.errors?(bundle.diagnostics)
  end

  test "missing frontmatter is an error diagnostic" do
    dir =
      ExOKF.TestSupport.write_temp_bundle(%{
        "nofm.md" => "# No frontmatter\n"
      })

    {:ok, bundle} = ExOKF.load(dir)
    assert Enum.any?(bundle.diagnostics.entries, &(&1.code == :missing_frontmatter))
  end

  test "nested index frontmatter errors" do
    dir =
      ExOKF.TestSupport.write_temp_bundle(%{
        "a.md" => """
        ---
        type: Reference
        title: A
        ---

        x
        """,
        "sub/index.md" => """
        ---
        okf_version: "0.1"
        ---

        # Nested
        """
      })

    {:ok, bundle} = ExOKF.load(dir)
    assert Enum.any?(bundle.diagnostics.entries, &(&1.code == :nested_index_frontmatter))
  end

  test "parses index and log entries" do
    bundle = ExOKF.TestSupport.sample_bundle()
    index = bundle.indexes["index.md"]
    assert length(index.entries) >= 1

    log = bundle.logs["log.md"]
    assert Enum.any?(log.entries, &(&1.date == "2026-05-28"))
  end

  test "rejects non-directory roots" do
    assert {:error, {:not_a_directory, _}} =
             ExOKF.load("/tmp/definitely-not-a-dir-ex-okf-#{:erlang.unique_integer([:positive])}")
  end
end
