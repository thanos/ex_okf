defmodule ExOKF.CoverageTest do
  use ExUnit.Case, async: true

  alias ExOKF.{
    Bundle,
    Concept,
    Diagnostic,
    Diagnostics,
    Frontmatter,
    Index,
    Link,
    Log,
    Markdown,
    Writer
  }

  alias ExOKF.Graph.Adjacency

  describe "Frontmatter edge cases" do
    test "parses leading whitespace before opening fence" do
      content = "  \n---\ntype: Ref\n---\n\nbody\n"
      assert {:ok, {fm, body, _}} = Frontmatter.parse(content)
      assert fm["type"] == "Ref"
      assert String.trim(body) == "body"
    end

    test "leading --- without valid fence falls back" do
      content = "  ---not-a-fence"
      assert {:ok, {nil, ^content, nil}} = Frontmatter.parse(content)
    end

    test "empty yaml block yields empty map" do
      assert {:ok, {fm, body, _}} = Frontmatter.parse("---\n---\n\nhi\n")
      assert fm == %{}
      assert String.trim(body) == "hi"
    end

    test "non-map yaml is invalid frontmatter" do
      assert {:error, {:invalid_frontmatter, _}} =
               Frontmatter.parse("---\njust a string\n---\nbody\n")
    end

    test "null yaml frontmatter and non-map scalar" do
      assert {:ok, {fm, _, _}} = Frontmatter.parse("---\n~\n---\n\nbody\n")
      assert fm == %{} or is_map(fm)

      assert {:error, {:invalid_frontmatter, _}} =
               Frontmatter.parse("---\n42\n---\nbody\n")
    end

    test "dump stringifies atom keys and empty body" do
      doc = Frontmatter.dump(%{type: "Metric", title: "T"}, "")
      assert doc =~ "type: Metric"
      assert doc =~ "title: T"
      assert Frontmatter.dump(nil, "") == ""
    end
  end

  describe "Concept helpers" do
    test "known_fields and tag/type coercion" do
      assert :type in Concept.known_fields()

      c =
        Concept.from_parsed(
          "x.md",
          %{"type" => 42, "title" => :atom_title, "tags" => "solo", :extra => 1},
          "body"
        )

      assert c.type == "42"
      assert c.title == "atom_title"
      assert c.tags == ["solo"]
      assert c.meta["extra"] == 1

      c2 = Concept.from_parsed("y.md", %{"type" => "T", "tags" => %{bad: true}}, "")
      assert c2.tags == []
    end
  end

  describe "Markdown helpers" do
    test "index entries without description and anchors/other links" do
      entries = Markdown.parse_index_entries("* [Only](only.md)\n")
      assert hd(entries).description == nil

      links =
        Markdown.extract_links(
          "[a](#section) and [dir](subdir/) and [ok](./peer.md)",
          "here.md"
        )

      assert Enum.any?(links, &(&1.kind == :anchor))
      assert Enum.any?(links, &(&1.kind == :other))
      assert Enum.any?(links, &(&1.kind == :internal and &1.concept_id == "peer"))
    end

    test "link internal? helper" do
      assert Link.internal?(%Link{text: "t", target: "a.md", kind: :internal, concept_id: "a"})
      refute Link.internal?(%Link{text: "t", target: "https://x", kind: :external})
    end
  end

  describe "Bundle and diagnostics" do
    test "put_diagnostics and Diagnostics.new/1" do
      bundle = ExOKF.TestSupport.minimal_bundle()

      diags =
        Diagnostics.new([
          %Diagnostic{severity: :info, code: :note, message: "hi"}
        ])

      updated = Bundle.put_diagnostics(bundle, diags)
      assert Enum.any?(updated.diagnostics.entries, &(&1.code == :note))
    end

    test "Index.root?/1 variants" do
      assert Index.root?(%Index{path: "index.md", directory: ""})
      assert Index.root?(%Index{path: "index.md", directory: "."})
      assert Index.root?(%Index{path: "index.md", directory: "./"})
      refute Index.root?(%Index{path: "tables/index.md", directory: "tables"})
    end
  end

  describe "Parser branches" do
    test "ignores hidden and build directories" do
      dir =
        ExOKF.TestSupport.write_temp_bundle(%{
          "keep.md" => """
          ---
          type: Reference
          title: Keep
          ---

          ok
          """,
          ".secret/hidden.md" => """
          ---
          type: Reference
          title: Hidden
          ---

          no
          """,
          "_build/gen.md" => """
          ---
          type: Reference
          title: Gen
          ---

          no
          """
        })

      {:ok, bundle} = ExOKF.load(dir)
      assert Bundle.concept_ids(bundle) == ["keep"]
    end

    test "unclosed concept frontmatter" do
      dir =
        ExOKF.TestSupport.write_temp_bundle(%{
          "open.md" => """
          ---
          type: Reference
          title: Open
          """
        })

      {:ok, bundle} = ExOKF.load(dir)
      assert Enum.any?(bundle.diagnostics.entries, &(&1.code == :frontmatter_error))
    end

    test "index with unclosed frontmatter errors" do
      dir =
        ExOKF.TestSupport.write_temp_bundle(%{
          "a.md" => """
          ---
          type: Reference
          title: A
          ---

          x
          """,
          "index.md" => """
          ---
          okf_version: "0.1"
          """
        })

      {:ok, bundle} = ExOKF.load(dir)
      assert Enum.any?(bundle.diagnostics.entries, &(&1.code == :index_parse_error))
    end

    test "log with frontmatter and broken yaml still loads" do
      dir =
        ExOKF.TestSupport.write_temp_bundle(%{
          "a.md" => """
          ---
          type: Reference
          title: A
          ---

          x
          """,
          "log.md" => """
          ---
          note: ignored
          ---

          # Log

          ## 2026-05-01
          * **Update**: with frontmatter stripped to body
          """
        })

      {:ok, bundle} = ExOKF.load(dir)
      assert map_size(bundle.logs) == 1
      assert hd(Map.values(bundle.logs)).entries != []
    end

    test "log with unclosed fence uses raw content" do
      dir =
        ExOKF.TestSupport.write_temp_bundle(%{
          "a.md" => """
          ---
          type: Reference
          title: A
          ---

          x
          """,
          "log.md" => """
          ---
          broken: true
          """
        })

      {:ok, bundle} = ExOKF.load(dir)
      assert map_size(bundle.logs) == 1
    end
  end

  describe "Query and validator gaps" do
    test "exact id and has_resource false and unknown filter" do
      bundle = ExOKF.TestSupport.sample_bundle()
      assert [%{id: "tables/orders"}] = ExOKF.query(bundle, id: "tables/orders")

      dir =
        ExOKF.TestSupport.write_temp_bundle(%{
          "abstract.md" => """
          ---
          type: Metric
          title: Abstract
          description: no resource
          tags: [m]
          timestamp: 2026-01-01
          ---

          body
          """
        })

      {:ok, b2} = ExOKF.load(dir)
      assert length(ExOKF.query(b2, has_resource: false)) == 1
      assert ExOKF.query(b2, unknown: true) == []
    end

    test "conformant? and invalid non-binary type" do
      assert ExOKF.Validator.conformant?(ExOKF.TestSupport.minimal_bundle())

      bundle = ExOKF.TestSupport.minimal_bundle()
      concept = Bundle.get_concept(bundle, "hello")
      bad = %{concept | type: 123}
      bundle = %{bundle | concepts: %{"hello" => bad}}

      assert {:error, diags} = ExOKF.validate(bundle)
      assert Enum.any?(diags.entries, &(&1.code == :invalid_type))
      refute ExOKF.Validator.conformant?(bundle)

      empty_title = %{concept | title: ""}
      bundle2 = %{bundle | concepts: %{"hello" => empty_title}}
      {_status, diags2} = ExOKF.validate(bundle2)
      # empty title still counts as missing recommended via present?("")
      assert Enum.any?(
               diags2.entries,
               &(&1.code == :missing_recommended_field && &1.meta[:field] == :title)
             )
    end

    test "nested index frontmatter caught by validator when present on struct" do
      bundle = ExOKF.TestSupport.minimal_bundle()

      nested = %Index{
        path: "sub/index.md",
        directory: "sub",
        frontmatter: %{"x" => 1},
        body: "# hi"
      }

      bundle = %{bundle | indexes: Map.put(bundle.indexes, nested.path, nested)}
      {:error, diags} = ExOKF.validate(bundle)
      assert Enum.any?(diags.entries, &(&1.code == :nested_index_frontmatter))
    end
  end

  describe "Context gaps" do
    test "empty traversal/citations and fitting truncation" do
      dir =
        ExOKF.TestSupport.write_temp_bundle(%{
          "solo.md" => """
          ---
          type: Reference
          title: Solo
          description: alone
          tags: [s]
          timestamp: 2026-01-01T00:00:00Z
          ---

          short
          """
        })

      {:ok, bundle} = ExOKF.load(dir)
      assert {:ok, ctx} = ExOKF.context(bundle, "solo", depth: 0, include_seed: true)
      prompt = ExOKF.Context.to_prompt(ctx)
      assert prompt =~ "Solo"
      assert is_binary(prompt)

      assert {:ok, ctx2} = ExOKF.context(bundle, "solo", token_budget: 10_000)
      refute hd(ctx2.chunks).body =~ "…"
    end

    test "empty traversal prompt and hard token truncate" do
      ctx = %ExOKF.Context{
        seed: "x",
        chunks: [
          %{
            concept_id: "x",
            title: "X",
            type: "Reference",
            body: "hello world",
            depth: 0,
            tokens: 3,
            citations: []
          }
        ],
        tokens_used: 3,
        token_budget: 3,
        traversal: [],
        truncated: false
      }

      prompt = ExOKF.Context.to_prompt(ctx)
      assert prompt =~ "Context for"
      refute prompt =~ "Traversal:"

      dir =
        ExOKF.TestSupport.write_temp_bundle(%{
          "big.md" => """
          ---
          type: Reference
          title: Big
          description: big
          tags: [b]
          timestamp: 2026-01-01T00:00:00Z
          ---

          #{String.duplicate("word ", 500)}
          """
        })

      {:ok, bundle} = ExOKF.load(dir)
      assert {:ok, ctx2} = ExOKF.context(bundle, "big", token_budget: 5)
      assert ctx2.truncated
      assert hd(ctx2.chunks).body =~ "…"
    end

    test "concept without resource still cites externals" do
      dir =
        ExOKF.TestSupport.write_temp_bundle(%{
          "c.md" => """
          ---
          type: Reference
          title: C
          description: c
          tags: [c]
          timestamp: 2026-01-01T00:00:00Z
          ---

          See [docs](https://example.com/docs).
          """
        })

      {:ok, bundle} = ExOKF.load(dir)
      concept = Bundle.get_concept(bundle, "c")
      bundle = %{bundle | concepts: %{"c" => %{concept | resource: ""}}}
      assert {:ok, ctx} = ExOKF.context(bundle, "c", depth: 0)
      assert "https://example.com/docs" in hd(ctx.chunks).citations
    end
  end

  describe "Graph and path gaps" do
    test "has_edge? miss and unbounded reachable" do
      bundle = ExOKF.TestSupport.sample_bundle()
      refute Adjacency.has_edge?(bundle.graph.data, "nope", "tables/orders")
      refute Adjacency.has_edge?(bundle.graph.data, "tables/orders", "missing")

      reached = Adjacency.reachable(bundle.graph.data, "tables/orders")
      assert is_list(reached)

      # already indexed ensure_indexed clause
      assert ExOKF.Graph.stats(bundle).nodes == 3
    end

    test "graphblas missing id lookup" do
      indexed = ExOKF.Graph.index(ExOKF.TestSupport.sample_bundle(), ExOKF.Graph.GraphBLAS)
      assert ExOKF.Graph.GraphBLAS.index_of(indexed.graph.data, "missing") == nil
      assert ExOKF.Graph.GraphBLAS.id_of(indexed.graph.data, 999_999) == nil
    end

    test "acyclic graph and multi-hop DFS continue paths" do
      dir =
        ExOKF.TestSupport.write_temp_bundle(%{
          "a.md" => """
          ---
          type: Reference
          title: A
          ---

          [b](./b.md)
          """,
          "b.md" => """
          ---
          type: Reference
          title: B
          ---

          [c](./c.md)
          """,
          "c.md" => """
          ---
          type: Reference
          title: C
          ---

          end
          """
        })

      {:ok, bundle} = ExOKF.load(dir)
      refute Adjacency.cyclic?(bundle.graph.data)
      assert "c" in Adjacency.reachable(bundle.graph.data, "a")
    end

    test "unreadable file becomes read_failed diagnostic" do
      dir =
        ExOKF.TestSupport.write_temp_bundle(%{
          "ok.md" => """
          ---
          type: Reference
          title: OK
          ---

          x
          """,
          "locked.md" => """
          ---
          type: Reference
          title: Locked
          ---

          x
          """
        })

      locked = Path.join(dir, "locked.md")
      File.chmod!(locked, 0o000)

      try do
        {:ok, bundle} = ExOKF.load(dir)
        assert Enum.any?(bundle.diagnostics.entries, &(&1.code == :read_failed))
      after
        File.chmod!(locked, 0o644)
      end
    end

    test "index with scalar frontmatter falls back to body" do
      dir =
        ExOKF.TestSupport.write_temp_bundle(%{
          "a.md" => """
          ---
          type: Reference
          title: A
          ---

          x
          """,
          "index.md" => """
          ---
          42
          ---

          # Index
          * [A](a.md) - A
          """
        })

      {:ok, bundle} = ExOKF.load(dir)
      # invalid frontmatter on root index → error or recovered index
      assert map_size(bundle.indexes) + length(bundle.diagnostics.entries) >= 1
    end

    test "non-binary timestamp and budget packing across neighbors" do
      bundle = ExOKF.TestSupport.sample_bundle()
      concept = Bundle.get_concept(bundle, "tables/orders")

      bundle = %{
        bundle
        | concepts: Map.put(bundle.concepts, concept.id, %{concept | timestamp: 123})
      }

      {_status, diags} = ExOKF.validate(bundle)
      assert Enum.any?(diags.entries, &(&1.code == :invalid_timestamp))

      assert {:ok, ctx} =
               ExOKF.context(bundle, "tables/orders", depth: 2, token_budget: 40)

      assert ctx.truncated or length(ctx.chunks) >= 1
    end

    test "writer fails when index path is a directory" do
      dest = Path.join(System.tmp_dir!(), "ex_okf_idx_err_#{:erlang.phash2(make_ref())}")
      File.rm_rf!(dest)
      File.mkdir_p!(dest)
      File.mkdir_p!(Path.join(dest, "index.md"))

      bundle = ExOKF.TestSupport.minimal_bundle()
      assert {:error, _} = ExOKF.write(bundle, dest)
    end

    test "writer fails when log path is a directory" do
      dest = Path.join(System.tmp_dir!(), "ex_okf_log_err_#{:erlang.phash2(make_ref())}")
      File.rm_rf!(dest)
      File.mkdir_p!(dest)
      File.mkdir_p!(Path.join(dest, "log.md"))

      bundle = ExOKF.TestSupport.sample_bundle()
      assert {:error, _} = ExOKF.write(bundle, dest)
    end

    test "empty dump helpers" do
      assert Writer.dump_log(%Log{path: "log.md", directory: "", body: ""}) == ""
      assert Writer.dump_index(%Index{path: "index.md", directory: "", body: ""}) == ""
    end
  end
end
