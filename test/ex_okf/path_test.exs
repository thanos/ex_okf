defmodule ExOKF.PathTest do
  use ExUnit.Case, async: true

  alias ExOKF.Path

  test "normalize and reserved" do
    assert Path.normalize("./foo\\bar.md") == "foo/bar.md"
    assert Path.reserved_name?("index.md")
    assert Path.reserved_name?("tables/log.md")
    refute Path.reserved_name?("tables/orders.md")
  end

  test "resolve edge cases" do
    assert Path.resolve_internal_target("a.md", "") == nil
    assert Path.resolve_internal_target("a.md", "subdir/") == nil
    assert Path.resolve_internal_target("a.md", "other") == "other"
    assert Path.resolve_internal_target("a.md", "file.json") == nil
    assert Path.external?("mailto:x@y.com")
  end
end
