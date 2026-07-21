defmodule ExOKF.WriterTest do
  use ExUnit.Case, async: true

  test "format task path preserves custom frontmatter via write" do
    bundle = ExOKF.TestSupport.minimal_bundle()
    dest = Path.join(System.tmp_dir!(), "ex_okf_fmt_#{System.unique_integer([:positive])}")
    assert :ok = ExOKF.write(bundle, dest)

    {:ok, reloaded} = ExOKF.load(dest)
    hello = ExOKF.Bundle.get_concept(reloaded, "hello")
    assert hello.meta["custom_field"] == "preserved"
    assert reloaded.okf_version == "0.1"
  end

  test "dump_concept emits frontmatter fences" do
    c = %ExOKF.Concept{
      id: "x",
      path: "x.md",
      type: "Metric",
      title: "X",
      body: "hello\n",
      meta: %{"ext" => 1}
    }

    doc = ExOKF.Writer.dump_concept(c)
    assert String.starts_with?(doc, "---\n")
    assert doc =~ "type: Metric"
    assert doc =~ "ext: 1"
    assert doc =~ "hello"
  end
end
