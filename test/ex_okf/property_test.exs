defmodule ExOKF.PropertyTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  property "concept_id round-trips with concept_path" do
    check all(
            parts <-
              list_of(string(:alphanumeric, min_length: 1, max_length: 8),
                min_length: 1,
                max_length: 4
              )
          ) do
      id = Enum.join(parts, "/")
      assert ExOKF.Path.concept_id(ExOKF.Path.concept_path(id)) == ExOKF.Path.normalize(id)
    end
  end

  property "frontmatter dump/parse preserves known keys" do
    check all(
            type <- string(:alphanumeric, min_length: 1, max_length: 20),
            title <- string(:alphanumeric, min_length: 1, max_length: 20)
          ) do
      fm = %{"type" => type, "title" => title}
      doc = ExOKF.Frontmatter.dump(fm, "body\n")
      assert {:ok, {parsed, body, _}} = ExOKF.Frontmatter.parse(doc)
      assert parsed["type"] == type
      assert parsed["title"] == title
      assert String.trim(body) == "body"
    end
  end
end
