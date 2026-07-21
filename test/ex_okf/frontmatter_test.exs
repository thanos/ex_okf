defmodule ExOKF.FrontmatterTest do
  use ExUnit.Case, async: true

  alias ExOKF.Frontmatter

  test "parses documents without frontmatter" do
    assert {:ok, {nil, body, nil}} = Frontmatter.parse("# Just markdown\n")
    assert body =~ "Just markdown"
  end

  test "errors on unclosed fence" do
    assert {:error, :unclosed_frontmatter} = Frontmatter.parse("---\ntype: X\n")
  end

  test "errors on invalid yaml" do
    assert {:error, {:yaml_parse_error, _}} =
             Frontmatter.parse("---\n[: invalid\n---\nbody\n")
  end

  test "dump without frontmatter" do
    assert Frontmatter.dump(nil, "hi") == "hi\n"
  end

  test "strips BOM" do
    content = "\uFEFF---\ntype: Ref\n---\n\nbody\n"
    assert {:ok, {fm, body, _}} = Frontmatter.parse(content)
    assert fm["type"] == "Ref"
    assert String.trim(body) == "body"
  end
end
