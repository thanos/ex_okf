defmodule Mix.Tasks.ExOkfTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  test "validate task succeeds on sample" do
    output =
      capture_io(fn ->
        Mix.Tasks.ExOkf.Validate.run([ExOKF.TestSupport.sample_fixture_path()])
      end)

    assert output =~ "Concepts: 3"
  end

  test "validate --quiet suppresses details" do
    output =
      capture_io(fn ->
        Mix.Tasks.ExOkf.Validate.run([ExOKF.TestSupport.minimal_fixture_path(), "--quiet"])
      end)

    assert output == ""
  end

  test "inspect task prints summary" do
    output =
      capture_io(fn ->
        Mix.Tasks.ExOkf.Inspect.run([ExOKF.TestSupport.minimal_fixture_path()])
      end)

    assert output =~ "hello"
  end

  test "graph task with adjacency and default backends" do
    out1 =
      capture_io(fn ->
        Mix.Tasks.ExOkf.Graph.run([
          ExOKF.TestSupport.minimal_fixture_path(),
          "--backend",
          "adjacency"
        ])
      end)

    assert out1 =~ "Adjacency"

    out2 =
      capture_io(fn ->
        Mix.Tasks.ExOkf.Graph.run([ExOKF.TestSupport.minimal_fixture_path()])
      end)

    assert out2 =~ "Adjacency"
  end

  test "graph task with graphblas backend" do
    output =
      capture_io(fn ->
        Mix.Tasks.ExOkf.Graph.run([
          ExOKF.TestSupport.sample_fixture_path(),
          "--backend",
          "graphblas"
        ])
      end)

    assert output =~ "GraphBLAS"
  end

  test "graph task rejects unknown backend" do
    assert_raise Mix.Error, fn ->
      Mix.Tasks.ExOkf.Graph.run([ExOKF.TestSupport.minimal_fixture_path(), "--backend", "nope"])
    end
  end

  test "context task prints prompt with token budget" do
    output =
      capture_io(fn ->
        Mix.Tasks.ExOkf.Context.run([
          ExOKF.TestSupport.sample_fixture_path(),
          "tables/orders",
          "--depth",
          "1",
          "--token-budget",
          "500"
        ])
      end)

    assert output =~ "tables/orders"
  end

  test "context task errors on unknown concept" do
    assert_raise Mix.Error, fn ->
      capture_io(fn ->
        Mix.Tasks.ExOkf.Context.run([ExOKF.TestSupport.minimal_fixture_path(), "missing"])
      end)
    end
  end

  test "format task rewrites bundle" do
    src = ExOKF.TestSupport.minimal_fixture_path()
    dest = Path.join(System.tmp_dir!(), "ex_okf_mix_fmt_#{:erlang.phash2(make_ref())}")

    output =
      capture_io(fn ->
        Mix.Tasks.ExOkf.Format.run([src, "--out", dest])
      end)

    assert output =~ "Wrote normalized"
    assert File.dir?(dest)
  end

  test "format refuses non-conformant bundle" do
    dir =
      ExOKF.TestSupport.write_temp_bundle(%{
        "bad.md" => """
        ---
        title: No Type
        ---

        body
        """
      })

    assert_raise Mix.Error, fn ->
      capture_io(fn ->
        Mix.Tasks.ExOkf.Format.run([dir])
      end)
    end
  end

  test "tasks require path arguments" do
    assert_raise Mix.Error, fn -> Mix.Tasks.ExOkf.Validate.run([]) end
    assert_raise Mix.Error, fn -> Mix.Tasks.ExOkf.Inspect.run([]) end
    assert_raise Mix.Error, fn -> Mix.Tasks.ExOkf.Graph.run([]) end
    assert_raise Mix.Error, fn -> Mix.Tasks.ExOkf.Context.run([]) end
    assert_raise Mix.Error, fn -> Mix.Tasks.ExOkf.Format.run([]) end
  end
end
